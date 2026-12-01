#!/usr/bin/env python3
"""Comprobaciones estáticas de las prácticas de la UD4 (no necesitan Docker).

  - Cada práctica tiene README.md, Dockerfile y docker-compose.yml.
  - Su README sigue la estructura común: Qué vas a aprender, Conceptos clave, El escenario,
    Puesta en marcha, Paso 1..N, Cuestiones de la práctica explicadas y Problemas frecuentes.
  - Cada práctica publica un puerto distinto (y ninguna el de la web de la documentación).
  - Cada práctica está en el nav de mkdocs.yml.
  - La documentación no usa expresiones vetadas y sus enlaces relativos apuntan a ficheros
    que existen.

Uso:  python3 tests/comprobar_repo.py      (desde la carpeta ud4/)
"""
import pathlib
import re
import sys

RAIZ = pathlib.Path(__file__).resolve().parent.parent
PUERTO_WEB = "8004"
VETADAS = re.compile(
    r"autoaprendizaje|aprendizaje aut[oó]nomo|guiad[ao]s?\b|gu[ií]a de aprendizaje|did[aá]ctic|pedag[oó]gic",
    re.I,
)
ESTRUCTURA = [
    "Qué vas a aprender",
    "Conceptos clave",
    "El escenario",
    "Puesta en marcha",
    "Paso 1",
    "Cuestiones de la práctica explicadas",
    "Problemas frecuentes",
]
errores = []


def error(fichero, msg):
    errores.append(f"{fichero.relative_to(RAIZ)}: {msg}")


def comprobar_practica(carpeta, puertos, nav):
    for nombre in ("README.md", "Dockerfile", "docker-compose.yml"):
        if not (carpeta / nombre).exists():
            error(carpeta, f"falta {nombre}")
    readme = carpeta / "README.md"
    if readme.exists():
        titulos = re.findall(r"^## (.*)", re.sub(r"```.*?```", "", readme.read_text(), flags=re.S), re.M)
        posiciones = []
        for esperado in ESTRUCTURA:
            pos = next((i for i, t in enumerate(titulos) if t.startswith(esperado)), None)
            if pos is None:
                error(readme, f"falta el apartado '## {esperado}'")
            else:
                posiciones.append(pos)
        if posiciones != sorted(posiciones):
            error(readme, "los apartados no siguen el orden común: " + ", ".join(ESTRUCTURA))
        if titulos and not titulos[-1].startswith("Problemas frecuentes"):
            error(readme, "'Problemas frecuentes' debe ser el último apartado")
        if f"practicas/{carpeta.name}/README.md" not in nav:
            error(readme, "no está en el nav de mkdocs.yml")
    compose = carpeta / "docker-compose.yml"
    if compose.exists():
        for puerto in re.findall(r'^\s*-\s*"(\d+):\d+"', compose.read_text(), re.M):
            if puerto == PUERTO_WEB:
                error(compose, f"el puerto {puerto} es el de la web de la documentación")
            elif puerto in puertos:
                error(compose, f"el puerto {puerto} ya lo usa {puertos[puerto]}")
            puertos[puerto] = carpeta.name


def comprobar_markdown(f):
    texto = f.read_text()
    for m in VETADAS.finditer(texto):
        error(f, f"expresión vetada '{m.group(0)}'")
    sin_codigo = re.sub(r"```.*?```", "", texto, flags=re.S)
    for destino in re.findall(r"\]\(([^)\s]+)\)", sin_codigo):
        destino = destino.strip("<>").split("#")[0]
        if not destino or re.match(r"[a-z]+:", destino):
            continue
        if not (f.parent / destino).exists():
            error(f, f"enlace roto: {destino}")


def main():
    nav = (RAIZ / "mkdocs.yml").read_text()
    puertos = {}
    practicas = sorted(p for p in (RAIZ / "practicas").iterdir() if p.is_dir())
    for carpeta in practicas:
        comprobar_practica(carpeta, puertos, nav)
    docs = sorted(p for p in RAIZ.rglob("*.md") if "site" not in p.parts)
    for f in docs:
        comprobar_markdown(f)
    print(f"Revisadas {len(practicas)} prácticas y {len(docs)} ficheros Markdown.")
    if errores:
        print("\nERRORES:")
        print("\n".join(f"  - {e}" for e in errores))
        sys.exit(1)
    print("Todo correcto.")


if __name__ == "__main__":
    main()

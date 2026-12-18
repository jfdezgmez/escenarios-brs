#!/usr/bin/env python3
"""Comprobaciones estáticas de las prácticas de la UD3 (no necesitan Docker).

Son las mismas que las de la UD2 (ud2/tests/comprobar_repo.py), y además:
  - El nombre y la subred de gestión de cada .clab.yml no se repiten tampoco en la UD2
    (con prefix: "" solo hay un laboratorio desplegado a la vez, pero sus redes conviven).

  - Cada .clab.yml se puede leer, tiene nombre y subred de gestión únicos.
  - Los cables (links) unen nodos que existen.
  - Cada puerto de switch usado en un cable está en la lista de su "lab-switch".
  - Ningún cable usa ether1 de un Mikrotik (es la interfaz de gestión).
  - Los startup-config y las carpetas montadas (binds) existen.
  - Los enlaces relativos de los ficheros .md apuntan a ficheros que existen.
  - La documentación no usa expresiones vetadas (lista VETADAS).
  - Cada práctica tiene su esquema.json, coherente con el .clab.yml (mismos nodos y cables),
    y su README lo incluye con <div class="esquema-red" data-esquema="esquema.json">.
  - Cada README de práctica termina con el apartado "Configurar la práctica de una vez
    (último recurso)", y su configurar-todo.sh, si lo tiene, es ejecutable.

Uso:  python3 tests/comprobar_repo.py      (desde la carpeta ud3/)
"""
import json
import pathlib
import re
import sys

import yaml

RAIZ = pathlib.Path(__file__).resolve().parent.parent
VETADAS = re.compile(r"autoaprendizaje|aprendizaje aut[oó]nomo|guiad[ao]s?\b|gu[ií]a de aprendizaje", re.I)

TIPOS_NODO = {"host", "servidor", "switch", "router", "mikrotik", "internet", "atacante"}

errores = []


def error(fichero, msg):
    errores.append(f"{fichero.relative_to(RAIZ)}: {msg}")


def puertos_lab_switch(exec_cmds):
    """Devuelve los puertos declarados en lab-switch, o None si el nodo no es un switch."""
    for cmd in exec_cmds or []:
        partes = str(cmd).split()
        if partes and partes[0] == "lab-switch":
            puertos = set()
            for arg in partes[1:]:
                trozos = arg.split(":")
                puertos.add(trozos[1] if trozos[0] in ("access", "trunk") else trozos[0])
            return puertos
    return None


def comprobar_topologia(f, nombres, subredes):
    try:
        topo = yaml.safe_load(f.read_text())
    except yaml.YAMLError as e:
        error(f, f"YAML no válido: {e}")
        return
    nombre = topo.get("name")
    subred = (topo.get("mgmt") or {}).get("ipv4-subnet")
    for valor, vistos, que in ((nombre, nombres, "name"), (subred, subredes, "mgmt.ipv4-subnet")):
        if not valor:
            error(f, f"falta {que}")
        elif valor in vistos:
            error(f, f"{que} '{valor}' repetido en {vistos[valor]}")
        else:
            vistos[valor] = f.name

    t = topo.get("topology", {})
    grupos = t.get("groups", {}) or {}
    nodos = t.get("nodes", {}) or {}
    for n, cfg in nodos.items():
        cfg = cfg or {}
        kind = cfg.get("kind") or (grupos.get(cfg.get("group"), {}) or {}).get("kind")
        if not kind:
            error(f, f"nodo {n}: sin kind")
        sc = cfg.get("startup-config")
        if sc and not (f.parent / sc).exists():
            error(f, f"nodo {n}: no existe startup-config {sc}")
        for b in cfg.get("binds", []) or []:
            origen = b.split(":")[0]
            if not origen.startswith("/") and not (f.parent / origen).exists():
                error(f, f"nodo {n}: no existe la carpeta montada {origen} (cread un .gitkeep o LEEME.txt)")

    usados = set()
    for link in t.get("links", []) or []:
        for ep in link.get("endpoints", []):
            nodo, _, ifc = ep.partition(":")
            if nodo not in nodos:
                error(f, f"cable {ep}: el nodo {nodo} no existe")
                continue
            if ep in usados:
                error(f, f"cable {ep}: interfaz usada en dos cables")
            usados.add(ep)
            cfg = nodos[nodo] or {}
            if cfg.get("kind") == "mikrotik_ros" and ifc == "ether1":
                error(f, f"cable {ep}: ether1 es la gestión de los Mikrotik; los datos empiezan en ether2")
            puertos = puertos_lab_switch(cfg.get("exec"))
            if puertos is not None and ifc not in puertos:
                error(f, f"cable {ep}: el puerto {ifc} no está en el lab-switch de {nodo}")


def comprobar_esquema(clab):
    """El esquema visual debe dibujar exactamente los nodos y cables del .clab.yml."""
    carpeta = clab.parent
    f = carpeta / "esquema.json"
    readme = carpeta / "README.md"
    if readme.exists() and 'data-esquema="esquema.json"' not in readme.read_text():
        error(readme, 'no incluye el esquema (<div class="esquema-red" data-esquema="esquema.json">)')
    if not f.exists():
        error(clab, "falta esquema.json (esquema visual de la práctica)")
        return
    try:
        esq = json.loads(f.read_text())
    except json.JSONDecodeError as e:
        error(f, f"JSON no válido: {e}")
        return
    for clave in ("titulo", "lienzo", "nodos", "cables", "pasos"):
        if clave not in esq:
            error(f, f"falta '{clave}'")
    if errores and errores[-1].startswith(str(f.relative_to(RAIZ))):
        return
    topo = (yaml.safe_load(clab.read_text()) or {}).get("topology", {})
    nodos_clab = set((topo.get("nodes") or {}).keys())
    nodos_esq = esq["nodos"]
    for n, cfg in nodos_esq.items():
        if cfg.get("tipo") not in TIPOS_NODO:
            error(f, f"nodo {n}: tipo '{cfg.get('tipo')}' no válido ({', '.join(sorted(TIPOS_NODO))})")
        if n not in nodos_clab and not cfg.get("opcional"):
            error(f, f"nodo {n}: no está en {clab.name} (si está comentado, marcadlo \"opcional\": true)")
    for n in nodos_clab - set(nodos_esq):
        error(f, f"falta el nodo {n} de {clab.name}")

    cables_clab = {frozenset(l.get("endpoints", [])) for l in topo.get("links", []) or []}
    cables_esq = set()
    for c in esq["cables"]:
        par = frozenset((c.get("a"), c.get("b")))
        for ep in par:
            if str(ep).split(":")[0] not in nodos_esq:
                error(f, f"cable {ep}: el nodo no está en el esquema")
        if not c.get("opcional"):
            cables_esq.add(par)
    for par in cables_clab - cables_esq:
        error(f, f"falta el cable {' — '.join(sorted(par))} de {clab.name}")
    for par in cables_esq - cables_clab:
        error(f, f"el cable {' — '.join(sorted(par))} no está en {clab.name} (si está comentado, marcadlo \"opcional\": true)")

    for i, paso in enumerate(esq["pasos"]):
        donde = f"paso {i} ({paso.get('titulo', '?')})"
        if not paso.get("titulo"):
            error(f, f"{donde}: falta titulo")
        enlace = paso.get("enlace", "")
        if enlace and not enlace.startswith("#"):
            error(f, f"{donde}: el enlace debe ser un ancla del README (#...)")
        refs = [k.split(":")[0] for k in paso.get("interfaces", {})] + list(paso.get("notas", {}))
        refs += list(paso.get("nodos", []))
        for t in paso.get("tuneles", []):
            refs += [t.get("a"), t.get("b")]
        for fl in paso.get("flujos", []):
            refs += fl.get("ruta", [])
            if fl.get("estado", "ok") not in ("ok", "bloqueado"):
                error(f, f"{donde}: estado de flujo '{fl.get('estado')}' no válido (ok | bloqueado)")
        for n in refs:
            if n not in nodos_esq:
                error(f, f"{donde}: el nodo {n} no está en el esquema")


def comprobar_markdown(f):
    texto = f.read_text()
    for m in VETADAS.finditer(texto):
        error(f, f"expresión vetada '{m.group(0)}' ")
    sin_codigo = re.sub(r"```.*?```", "", texto, flags=re.S)
    for destino in re.findall(r"\]\(([^)\s]+)\)", sin_codigo):
        destino = destino.strip("<>").split("#")[0]
        if not destino or re.match(r"[a-z]+:", destino):
            continue
        if not (f.parent / destino).exists():
            error(f, f"enlace roto: {destino}")


APARTADO_FINAL = "## Configurar la práctica de una vez (último recurso)"


def comprobar_configurar_todo(clab):
    """Apartado final del README y, si existe, el script configurar-todo.sh ejecutable."""
    carpeta = clab.parent
    readme = carpeta / "README.md"
    script = carpeta / "configurar-todo.sh"
    if readme.exists():
        texto = readme.read_text()
        titulos = re.findall(r"^## .*", texto, re.M)
        if APARTADO_FINAL not in titulos:
            error(readme, f"falta el apartado '{APARTADO_FINAL}'")
        elif titulos[-1] != APARTADO_FINAL:
            error(readme, f"'{APARTADO_FINAL}' debe ser el último apartado")
        if script.exists() and "configurar-todo.sh" not in texto:
            error(readme, "no menciona su configurar-todo.sh")
    if script.exists() and not script.stat().st_mode & 0o111:
        error(script, "no es ejecutable (chmod +x y git add de nuevo)")


def main():
    nombres, subredes = {}, {}
    for f in sorted(RAIZ.parent.glob("ud2/practicas/*/*.clab.yml")):
        topo = yaml.safe_load(f.read_text()) or {}
        nombres[topo.get("name")] = f"ud2/{f.name}"
        subredes[(topo.get("mgmt") or {}).get("ipv4-subnet")] = f"ud2/{f.name}"
    topologias = sorted(RAIZ.glob("practicas/*/*.clab.yml"))
    for f in topologias:
        comprobar_topologia(f, nombres, subredes)
        comprobar_esquema(f)
        comprobar_configurar_todo(f)
    docs = sorted(p for p in RAIZ.rglob("*.md") if "clab-" not in str(p))
    for f in docs:
        comprobar_markdown(f)
    print(f"Revisadas {len(topologias)} topologías y {len(docs)} ficheros Markdown.")
    if errores:
        print("\nERRORES:")
        print("\n".join(f"  - {e}" for e in errores))
        sys.exit(1)
    print("Todo correcto.")


if __name__ == "__main__":
    main()

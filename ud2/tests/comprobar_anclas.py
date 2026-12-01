#!/usr/bin/env python3
"""Comprueba que el "enlace" de cada paso de los esquema.json apunta a un apartado que existe
en la web generada (si se cambia un título del README, cambia su ancla).

Uso (desde ud2/, después de construir la web):
    docker compose run --rm -v /tmp/site:/site docs build -d /site
    python3 tests/comprobar_anclas.py /tmp/site
"""
import json
import pathlib
import re
import sys

RAIZ = pathlib.Path(__file__).resolve().parent.parent


def main():
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    web = pathlib.Path(sys.argv[1])
    errores = []
    esquemas = sorted(RAIZ.glob("practicas/*/esquema.json"))
    for f in esquemas:
        pagina = web / "practicas" / f.parent.name / "index.html"
        if not pagina.exists():
            errores.append(f"{f.parent.name}: no está en la web ({pagina}); ¿falta en el nav de mkdocs.yml?")
            continue
        ids = set(re.findall(r'id="([^"]+)"', pagina.read_text()))
        for paso in json.loads(f.read_text())["pasos"]:
            enlace = paso.get("enlace", "")
            if enlace and enlace[1:] not in ids:
                errores.append(f"{f.relative_to(RAIZ)}: paso '{paso.get('corto')}': el ancla {enlace} no existe en el README")
    print(f"Revisados {len(esquemas)} esquemas.")
    if errores:
        print("\nERRORES:\n" + "\n".join(f"  - {e}" for e in errores))
        sys.exit(1)
    print("Todas las anclas existen.")


if __name__ == "__main__":
    main()

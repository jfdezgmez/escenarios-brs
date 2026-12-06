# Esquemas visuales de las prácticas

Cada práctica de la UD2 y de la UD3 tiene un `esquema.json` junto a su README. La web de la documentación (`docker compose up` en `ud2/` o en `ud3/`) lo dibuja como un esquema interactivo: el alumno avanza paso a paso y ve qué tiene que configurar en cada equipo, qué tráfico debe pasar y cuál debe bloquearse.

En el README, justo después del primer párrafo de **El escenario**:

```html
<div class="esquema-red" data-esquema="esquema.json">Esquema interactivo paso a paso: ábrelo en la web de la documentación (<code>docker compose up</code> en <code>ud2/</code> y entra en http://localhost:8000).</div>
```

En GitHub se ve solo el texto; en la web, el esquema. Para abrir directamente un paso: `.../practicas/p1-subnetting/?paso=3`.

El componente (`esquema.js` y `esquema.css`) es el mismo para las dos unidades: `ud3/docs/esquema` es un enlace a esta carpeta. Un cambio aquí afecta a las dos webs.

`tests/comprobar_repo.py` de cada unidad comprueba que el esquema existe, que el README lo incluye y que tiene **exactamente los mismos nodos y cables** que el `.clab.yml`. Si cambiáis la topología, actualizad el esquema.

## Formato

```json
{
  "titulo": "Práctica 1 · Subnetting de 10.10.10.0/24",
  "lienzo": [1060, 790],
  "zonas":  [{"x": 20, "y": 15, "w": 300, "h": 280, "etiqueta": "Administración", "color": "azul"}],
  "nodos":  {"adm1": {"tipo": "host", "x": 90, "y": 75}},
  "cables": [{"a": "adm1:eth0", "b": "sw-adm:e0"}],
  "pasos":  [{"corto": "Inicio", "titulo": "...", "texto": "...", "enlace": "#el-escenario"}]
}
```

| Clave | Contenido |
| --- | --- |
| `lienzo` | Ancho y alto del dibujo en píxeles. Unos 1000–1100 de ancho; el alto, el que haga falta. |
| `zonas` | Rectángulos de fondo para agrupar equipos (subred, VLAN, sede, DMZ, Internet). `color`: `azul`, `verde`, `naranja`, `rojo`, `morado`, `gris`. |
| `nodos` | Un nodo por cada nodo del `.clab.yml`, con el mismo nombre. `tipo`: `host`, `servidor`, `switch`, `router` (router Linux), `mikrotik`, `internet`, `atacante`. Opcionales: `etiqueta` (nombre que se muestra, por ejemplo `RL`), `tarjeta` (`abajo` por defecto, `arriba`, `izquierda`, `derecha`: dónde va el recuadro con lo configurado) y `opcional: true` (nodo comentado en el `.clab.yml` que solo aparece en algún paso). |
| `cables` | Uno por cada `links` del `.clab.yml`, con los mismos extremos `nodo:interfaz`. Opcionales: `tipo` (`troncal` para 802.1Q, `wan` para enlaces hacia Internet u otra sede), `etiqueta` (texto en mitad del cable, por ejemplo las VLAN de un troncal) y `opcional: true` (cable comentado). |
| `pasos` | Los pasos del README, en orden. El primero es el escenario inicial. |

### Cada paso

| Clave | Contenido |
| --- | --- |
| `corto` | Texto del botón (`Inicio`, `1`, `2a`...). |
| `titulo`, `texto` | Lo que se muestra bajo el esquema: qué se hace en el paso y por qué. Breve. |
| `enlace` | Ancla del apartado del README: el título en minúsculas, sin tildes ni signos, con guiones (`## Paso 5: rutas` → `#paso-5-rutas`). |
| `interfaces` | `{"nodo:interfaz": "10.10.10.1/25"}`. Se muestra en la tarjeta del nodo. Varias líneas con `\n`. Vale para interfaces que no son cables (`wg0`, `vlan10`, `l2tp-out1`). |
| `notas` | `{"nodo": "texto"}`: rutas, reglas, servicios. Varias líneas con `\n`. Sustituye a la nota anterior del mismo nodo, así que repetid lo que deba seguir viéndose; solo se resaltan las líneas nuevas. `"nodo": null` borra la nota. |
| `tuneles` | `[{"a": "left", "b": "right", "etiqueta": "IPsec ESP", "curva": 60}]`: túnel dibujado como un tubo sobre la red. `curva` (opcional) separa el tubo de los cables. Un túnel con el mismo `id` (por defecto, `"a-b"`) que otro de un paso anterior lo sustituye: así se cambia su etiqueta, por ejemplo de modo transporte a modo túnel. |
| `quitar` | `["left-right"]`: ids de túneles que dejan de dibujarse a partir de este paso. |
| `flujos` | `[{"ruta": ["adm1", "sw-adm", "rl"], "etiqueta": "adm1 → rl: responde", "estado": "ok"}]`: tráfico que se prueba en ese paso, nodo a nodo. `estado`: `ok` (debe pasar) o `bloqueado` (debe cortarse; la ruta termina donde se corta). Se numeran en el esquema y el texto va en la lista de debajo. Con un solo nodo (`["adm1"]`) se marca que el propio equipo lo descarta. `hasta` (opcional) pone la cruz sobre un nodo concreto de la ruta. |
| `nodos` | Nodos `opcional` que aparecen a partir de este paso. |

`interfaces`, `notas`, `tuneles` y `nodos` se acumulan: lo configurado en un paso sigue visible en los siguientes, y lo nuevo del paso actual se resalta en naranja. Los `flujos` solo se ven en su paso.

## Criterios

- El esquema enseña **qué** se configura y **dónde**; el **porqué** está en el README.
- Coloca los equipos como en el diagrama del README, con las zonas de cada red. Deja sitio bajo cada nodo para su tarjeta.
- Un paso del esquema por cada paso del README que cambie algo visible: direcciones, rutas, reglas, túneles, pruebas.
- Las IPs, interfaces y nombres deben coincidir con el `.clab.yml`, los `configs/` y los comandos del README.

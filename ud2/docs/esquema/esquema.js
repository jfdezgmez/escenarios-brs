/*
 * Esquema interactivo de una práctica de Containerlab.
 *
 * En el README de la práctica:
 *   <div class="esquema-red" data-esquema="esquema.json">texto alternativo para GitHub</div>
 *
 * Formato de esquema.json (ver docs/esquema/README.md):
 *   lienzo  [ancho, alto]
 *   zonas   [{x, y, w, h, etiqueta, color}]
 *   nodos   {nombre: {tipo, x, y, etiqueta?, tarjeta?: abajo|arriba|izquierda|derecha, opcional?: true}}
 *           tipo: host servidor switch router mikrotik internet atacante
 *   cables  [{a: "nodo:ifc", b: "nodo:ifc", tipo?: troncal|wan, opcional?: true}]
 *   pasos   [{titulo, texto, enlace?, interfaces?: {"nodo:ifc": texto}, notas?: {nodo: texto},
 *             tuneles?: [{a, b, etiqueta, id?, curva?}], quitar?: [ids de túneles],
 *             flujos?: [{ruta: [nodos], etiqueta, estado: ok|bloqueado}],
 *             nodos?: [nodos opcionales que aparecen en este paso]}]
 *
 * interfaces, notas, tuneles y nodos se acumulan de un paso al siguiente; los flujos solo se
 * dibujan en su paso. Lo que se añade en el paso actual aparece resaltado (en las notas, solo las
 * líneas que no estaban antes). Un túnel con el mismo id que otro anterior lo sustituye.
 */
(function () {
  "use strict";
  var NS = "http://www.w3.org/2000/svg";

  function el(nombre, attrs, padre) {
    var e = document.createElementNS(NS, nombre);
    for (var k in attrs) if (attrs[k] !== undefined) e.setAttribute(k, attrs[k]);
    if (padre) padre.appendChild(e);
    return e;
  }
  function texto(padre, x, y, contenido, clase, ancla) {
    var t = el("text", { x: x, y: y, class: clase, "text-anchor": ancla || "middle" }, padre);
    t.textContent = contenido;
    return t;
  }
  function html(nombre, clase, padre, contenido) {
    var e = document.createElement(nombre);
    if (clase) e.className = clase;
    if (contenido !== undefined) e.textContent = contenido;
    if (padre) padre.appendChild(e);
    return e;
  }

  /* ---------- Iconos (centrados en 0,0; unos 44 px) ---------- */
  var ICONOS = {
    host: function (g) {
      el("rect", { x: -20, y: -17, width: 40, height: 27, rx: 3, class: "ic-cuerpo" }, g);
      el("rect", { x: -16, y: -13, width: 32, height: 19, rx: 1, class: "ic-pantalla" }, g);
      el("path", { d: "M-7 10 L-9 17 L9 17 L7 10 Z", class: "ic-cuerpo" }, g);
    },
    atacante: function (g) {
      ICONOS.host(g);
      el("path", { d: "M-6 -9 L6 3 M6 -9 L-6 3", class: "ic-trazo" }, g);
    },
    servidor: function (g) {
      el("rect", { x: -15, y: -21, width: 30, height: 42, rx: 3, class: "ic-cuerpo" }, g);
      [-13, -3, 7].forEach(function (y) {
        el("rect", { x: -10, y: y, width: 20, height: 6, rx: 1, class: "ic-pantalla" }, g);
      });
    },
    switch: function (g) {
      el("rect", { x: -24, y: -13, width: 48, height: 26, rx: 4, class: "ic-cuerpo" }, g);
      el("path", { d: "M-14 -4 H12 M7 -8 L12 -4 L7 0 M14 5 H-12 M-7 1 L-12 5 L-7 9", class: "ic-trazo" }, g);
    },
    router: function (g) {
      el("circle", { r: 20, class: "ic-cuerpo" }, g);
      el("path", {
        d: "M-12 -6 H-3 M-6 -9 L-3 -6 L-6 -3 M12 6 H3 M6 3 L3 6 L6 9 M-6 12 V3 M-9 6 L-6 3 L-3 6 M6 -12 V-3 M3 -6 L6 -3 L9 -6",
        class: "ic-trazo",
      }, g);
    },
    mikrotik: function (g) {
      ICONOS.router(g);
      texto(g, 0, 33, "RouterOS", "ic-marca");
    },
    internet: function (g) {
      el("path", {
        d: "M-22 10 C-32 10 -32 -6 -20 -6 C-20 -18 -2 -22 4 -12 C10 -20 26 -14 22 -2 C32 0 30 12 20 12 Z",
        class: "ic-cuerpo",
      }, g);
    },
  };

  /* ---------- Utilidades geométricas ---------- */
  function puntoHacia(a, b, d) {
    var dx = b.x - a.x, dy = b.y - a.y, l = Math.sqrt(dx * dx + dy * dy) || 1;
    return { x: a.x + (dx * d) / l, y: a.y + (dy * d) / l };
  }
  function nodoDe(extremo) { return extremo.split(":")[0]; }
  function ifcDe(extremo) { return extremo.split(":")[1] || ""; }

  /* Acumula el estado de los pasos 0..i; marca lo que es nuevo en el paso i */
  function estadoHasta(esq, i) {
    var est = { interfaces: {}, notas: {}, tuneles: [], visibles: {}, nuevos: {} };
    for (var p = 0; p <= i; p++) {
      var paso = esq.pasos[p], actual = p === i;
      Object.keys(paso.interfaces || {}).forEach(function (k) {
        est.interfaces[k] = paso.interfaces[k];
        if (actual) est.nuevos["i:" + k] = true;
      });
      Object.keys(paso.notas || {}).forEach(function (k) {
        // Solo se resaltan las líneas que no estaban ya en la nota anterior del nodo
        if (actual && paso.notas[k] !== null) {
          var antes = String(est.notas[k] || "").split("\n");
          est.nuevos["n:" + k] = String(paso.notas[k]).split("\n").filter(function (l) {
            return antes.indexOf(l) < 0;
          });
        }
        if (paso.notas[k] === null) delete est.notas[k];   // null borra la nota sin resaltar nada
        else est.notas[k] = paso.notas[k];
      });
      // Un túnel con el mismo id (por defecto, sus extremos) sustituye al anterior; "quitar" los retira
      (paso.quitar || []).forEach(function (id) {
        est.tuneles = est.tuneles.filter(function (o) { return o.id !== id; });
      });
      (paso.tuneles || []).forEach(function (t) {
        var id = t.id || t.a + "-" + t.b;
        est.tuneles = est.tuneles.filter(function (o) { return o.id !== id; });
        est.tuneles.push({ t: t, nuevo: actual, id: id });
      });
      (paso.nodos || []).forEach(function (n) {
        est.visibles[n] = true;
        if (actual) est.nuevos["v:" + n] = true;
      });
    }
    est.flujos = esq.pasos[i].flujos || [];
    return est;
  }

  /* ---------- Dibujo ---------- */
  function dibujar(svg, esq, i) {
    while (svg.firstChild) svg.removeChild(svg.firstChild);
    var est = estadoHasta(esq, i);
    var nodos = esq.nodos;
    function visible(n) { return nodos[n] && (!nodos[n].opcional || est.visibles[n]); }

    // Maquetación de cada nodo: nombre y tarjeta, con sus cajas para que las etiquetas no las pisen
    var maq = {};
    Object.keys(nodos).forEach(function (nombre) {
      var n = nodos[nombre], lineas = [];
      Object.keys(est.interfaces).forEach(function (k) {
        if (nodoDe(k) !== nombre) return;
        String(est.interfaces[k]).split("\n").forEach(function (v, j) {
          lineas.push({ t: (j === 0 ? ifcDe(k) : "") + "\u2002" + v, nuevo: est.nuevos["i:" + k], ifc: true });
        });
      });
      if (est.notas[nombre]) {
        String(est.notas[nombre]).split("\n").forEach(function (v) {
          var nuevas = est.nuevos["n:" + nombre] || [];
          lineas.push({ t: v, nuevo: nuevas.indexOf(v) >= 0 });
        });
      }
      var y = n.tipo === "mikrotik" ? 48 : 36;
      var nom = n.etiqueta || nombre;
      var wn = nom.length * 7.6 + 6;
      var cajas = [
        { x1: n.x - 26, y1: n.y - 24, x2: n.x + 26, y2: n.y + 22 },
        { x1: n.x - wn / 2, y1: n.y + y - 13, x2: n.x + wn / 2, y2: n.y + y + 4 },
      ];
      var m = { y: y, nombre: nom, lineas: lineas, cajas: cajas };
      if (lineas.length) {
        m.ancho = Math.max.apply(null, lineas.map(function (l) { return l.t.length; })) * 6.3 + 14;
        m.alto = lineas.length * 15 + 7;
        var pos = n.tarjeta || "abajo";
        m.tx = pos === "derecha" ? 30 : pos === "izquierda" ? -30 - m.ancho : -m.ancho / 2;
        m.ty = pos === "abajo" ? y + 6 : pos === "arriba" ? -28 - m.alto : -m.alto / 2;
        cajas.push({ x1: n.x + m.tx, y1: n.y + m.ty, x2: n.x + m.tx + m.ancho, y2: n.y + m.ty + m.alto });
      }
      maq[nombre] = m;
    });
    function dentro(p, cajas) {
      return cajas.some(function (c) {
        return p.x > c.x1 - 14 && p.x < c.x2 + 14 && p.y > c.y1 - 9 && p.y < c.y2 + 9;
      });
    }

    el("defs", {}, svg).innerHTML =
      '<marker id="flecha-ok" viewBox="0 0 10 10" refX="8" refY="5" markerWidth="7" markerHeight="7" orient="auto-start-reverse"><path d="M0 0 L10 5 L0 10 z" class="flujo-ok-punta"/></marker>';

    // Zonas
    var gz = el("g", { class: "capa-zonas" }, svg);
    (esq.zonas || []).forEach(function (z) {
      el("rect", { x: z.x, y: z.y, width: z.w, height: z.h, rx: 14, class: "zona zona-" + (z.color || "gris") }, gz);
      texto(gz, z.x + 12, z.y + 20, z.etiqueta, "zona-etiqueta zona-txt-" + (z.color || "gris"), "start");
    });

    // Túneles (debajo de los cables)
    var gt = el("g", { class: "capa-tuneles" }, svg);
    est.tuneles.forEach(function (o) {
      var a = nodos[o.t.a], b = nodos[o.t.b];
      if (!a || !b) return;
      var mx = (a.x + b.x) / 2, my = (a.y + b.y) / 2 - (o.t.curva === undefined ? 60 : o.t.curva);
      var d = "M" + a.x + " " + a.y + " Q" + mx + " " + my + " " + b.x + " " + b.y;
      el("path", { d: d, class: "tunel" + (o.nuevo ? " nuevo" : "") }, gt);
      el("path", { d: d, class: "tunel-borde" }, gt);
      var ex = (a.x + 2 * mx + b.x) / 4, ey = (a.y + 2 * my + b.y) / 4;
      etiquetaCaja(gt, ex, ey, o.t.etiqueta, "tunel-etiqueta" + (o.nuevo ? " nuevo" : ""));
    });

    // Cables
    var gc = el("g", { class: "capa-cables" }, svg);
    var gi = el("g", { class: "capa-ifc" }, svg);
    esq.cables.forEach(function (c) {
      var na = nodoDe(c.a), nb = nodoDe(c.b);
      if (!visible(na) || !visible(nb)) return;
      var A = nodos[na], B = nodos[nb];
      var nuevo = (est.nuevos["v:" + na] || est.nuevos["v:" + nb]) ? " nuevo" : "";
      el("line", { x1: A.x, y1: A.y, x2: B.x, y2: B.y, class: "cable cable-" + (c.tipo || "normal") + nuevo }, gc);
      [[A, B, c.a], [B, A, c.b]].forEach(function (par) {
        // Etiqueta de interfaz pegada al nodo, pero fuera de su nombre y su tarjeta
        var cajas = maq[nodoDe(par[2])].cajas, d = 34, p = puntoHacia(par[0], par[1], d);
        while (dentro(p, cajas) && d < 220) { d += 4; p = puntoHacia(par[0], par[1], d); }
        var ifc = ifcDe(par[2]);
        var w = ifc.length * 6.2 + 8;
        el("rect", { x: p.x - w / 2, y: p.y - 8, width: w, height: 15, rx: 7, class: "ifc-fondo" }, gi);
        texto(gi, p.x, p.y + 3.5, ifc, "ifc-txt");
      });
      if (c.etiqueta) {
        etiquetaCaja(gi, (A.x + B.x) / 2, (A.y + B.y) / 2, c.etiqueta, "cable-etiqueta");
      }
    });

    // Flujos del paso
    var gf = el("g", { class: "capa-flujos" }, svg);
    est.flujos.forEach(function (f, k) {
      var pts = f.ruta.filter(function (n) { return nodos[n]; }).map(function (n) {
        return nodos[n].x + (k % 4) * 5 + "," + (nodos[n].y + (k % 4) * 5);
      });
      var ok = f.estado !== "bloqueado";
      if (pts.length < 2) {
        // Ruta de un solo nodo: el propio equipo descarta el tráfico (por ejemplo, su OUTPUT)
        var solo = nodos[f.ruta[0]];
        if (solo && !ok) {
          el("path", { d: "M" + (solo.x + 12) + " " + (solo.y - 30) + " l16 16 m0 -16 l-16 16", class: "flujo-corte" }, gf);
        }
        return;
      }
      el("polyline", {
        points: pts.join(" "),
        class: "flujo " + (ok ? "flujo-ok" : "flujo-bloqueado"),
        "marker-end": ok ? "url(#flecha-ok)" : undefined,
      }, gf);
      var ult = f.ruta[f.ruta.length - 1], pen = f.ruta[f.ruta.length - 2];
      if (!ok) {
        // La cruz se dibuja donde se corta el tráfico: en "hasta" si se indica, o en el último nodo
        var corte = nodos[f.hasta || ult];
        var q = f.hasta ? corte : puntoHacia(nodos[ult], nodos[pen], 30);
        el("path", { d: "M" + (q.x - 9) + " " + (q.y - 9) + " l18 18 m0 -18 l-18 18", class: "flujo-corte" }, gf);
      }
    });

    // Nodos
    var gn = el("g", { class: "capa-nodos" }, svg);
    Object.keys(nodos).forEach(function (nombre) {
      if (!visible(nombre)) return;
      var n = nodos[nombre];
      var g = el("g", {
        class: "nodo nodo-" + n.tipo + (est.nuevos["v:" + nombre] ? " nuevo" : ""),
        transform: "translate(" + n.x + "," + n.y + ")",
      }, gn);
      (ICONOS[n.tipo] || ICONOS.host)(g);
      var m = maq[nombre];
      texto(g, 0, m.y, m.nombre, "nodo-nombre");
      if (m.lineas.length) {
        el("rect", { x: m.tx, y: m.ty, width: m.ancho, height: m.alto, rx: 5, class: "tarjeta" }, g);
        m.lineas.forEach(function (l, j) {
          texto(g, m.tx + 7, m.ty + 15 + j * 15, l.t, "tarjeta-txt" + (l.nuevo ? " nuevo" : "") + (l.ifc ? " mono" : ""), "start");
        });
      }
    });

    // Número de cada flujo junto a su equipo de origen (el texto va en la lista bajo el esquema)
    var gb = el("g", { class: "capa-num" }, svg);
    var total = {}, porOrigen = {};
    est.flujos.forEach(function (f) { total[f.ruta[0]] = (total[f.ruta[0]] || 0) + 1; });
    est.flujos.forEach(function (f, k) {
      var o = nodos[f.ruta[0]];
      if (!o) return;
      var j = porOrigen[f.ruta[0]] = (porOrigen[f.ruta[0]] || 0) + 1;
      var cx = o.x - 30 - (total[f.ruta[0]] - j) * 21;
      var g = el("g", { class: "flujo-num " + (f.estado === "bloqueado" ? "bloqueado" : "ok") }, gb);
      el("circle", { cx: cx, cy: o.y - 22, r: 10 }, g);
      texto(g, cx, o.y - 18, String(k + 1));
    });
  }

  function etiquetaCaja(padre, x, y, contenido, clase) {
    var g = el("g", { class: clase }, padre);
    var w = String(contenido).length * 6.6 + 14;
    el("rect", { x: x - w / 2, y: y - 10, width: w, height: 19, rx: 9 }, g);
    texto(g, x, y + 4, contenido);
  }

  /* ---------- Componente ---------- */
  function montar(cont) {
    if (cont.dataset.montado) return;
    cont.dataset.montado = "1";
    var url = cont.getAttribute("data-esquema");
    fetch(url)
      .then(function (r) {
        if (!r.ok) throw new Error(r.status + " " + url);
        return r.json();
      })
      .then(function (esq) { construir(cont, esq); })
      .catch(function (e) {
        cont.textContent = "No se pudo cargar el esquema (" + e.message + ").";
      });
  }

  function construir(cont, esq) {
    cont.textContent = "";
    cont.classList.add("listo");
    var cab = html("div", "esq-cabecera", cont);
    html("div", "esq-titulo", cab, esq.titulo || "Esquema del escenario");
    var pasos = html("div", "esq-pasos", cab);
    var lienzo = html("div", "esq-lienzo", cont);
    var svg = el("svg", {
      viewBox: "0 0 " + esq.lienzo[0] + " " + esq.lienzo[1],
      role: "img",
      "aria-label": esq.titulo || "Esquema del escenario",
    }, lienzo);
    var info = html("div", "esq-info", cont);
    var infoTit = html("div", "esq-info-titulo", info);
    var infoTxt = html("div", "esq-info-texto", info);
    var infoFlujos = html("ol", "esq-flujos", info);
    var pie = html("div", "esq-pie", cont);
    var ant = html("button", "esq-btn", pie, "← Anterior");
    var enlace = html("a", "esq-enlace", pie, "Ir a este paso en la práctica ↓");
    var sig = html("button", "esq-btn", pie, "Siguiente →");
    leyenda(cont);

    var botones = esq.pasos.map(function (p, i) {
      var b = html("button", "esq-paso", pasos, p.corto || (i === 0 ? "Inicio" : String(i)));
      b.title = p.titulo;
      b.addEventListener("click", function () { ir(i); });
      return b;
    });
    var actual = 0;
    function ir(i) {
      actual = Math.max(0, Math.min(esq.pasos.length - 1, i));
      var p = esq.pasos[actual];
      dibujar(svg, esq, actual);
      botones.forEach(function (b, j) {
        b.classList.toggle("activo", j === actual);
        b.classList.toggle("hecho", j < actual);
      });
      infoTit.textContent = p.titulo;
      infoTxt.textContent = p.texto || "";
      infoFlujos.textContent = "";
      (p.flujos || []).forEach(function (f) {
        var bloq = f.estado === "bloqueado";
        var li = html("li", bloq ? "bloqueado" : "ok", infoFlujos);
        html("span", "esq-flujo-marca", li, bloq ? "\u2716" : "\u2714");
        li.appendChild(document.createTextNode(f.etiqueta || f.ruta[0] + " \u2192 " + f.ruta[f.ruta.length - 1]));
      });
      if (p.enlace) {
        enlace.href = p.enlace;
        enlace.style.visibility = "visible";
      } else {
        enlace.style.visibility = "hidden";
      }
      ant.disabled = actual === 0;
      sig.disabled = actual === esq.pasos.length - 1;
    }
    ant.addEventListener("click", function () { ir(actual - 1); });
    sig.addEventListener("click", function () { ir(actual + 1); });
    cont.tabIndex = 0;
    cont.addEventListener("keydown", function (e) {
      if (e.key === "ArrowRight") ir(actual + 1);
      if (e.key === "ArrowLeft") ir(actual - 1);
    });
    // ?paso=N en la URL abre directamente ese paso (útil para enlazarlo en clase)
    var inicial = parseInt(new URLSearchParams(location.search).get("paso"), 10);
    ir(isNaN(inicial) ? 0 : inicial);
  }

  function leyenda(cont) {
    var l = html("div", "esq-leyenda", cont);
    [
      ["ley-nuevo", "Lo que configuras en este paso"],
      ["ley-hecho", "Configurado en pasos anteriores"],
      ["ley-ok", "Tráfico que debe pasar"],
      ["ley-bloq", "Tráfico que debe bloquearse"],
      ["ley-troncal", "Troncal 802.1Q / enlace WAN"],
    ].forEach(function (x) {
      var s = html("span", "", l);
      html("i", x[0], s);
      s.appendChild(document.createTextNode(x[1]));
    });
  }

  function iniciar() {
    document.querySelectorAll(".esquema-red[data-esquema]").forEach(montar);
  }
  if (window.document$ && window.document$.subscribe) {
    window.document$.subscribe(iniciar);
  } else if (document.readyState === "loading") {
    document.addEventListener("DOMContentLoaded", iniciar);
  } else {
    iniciar();
  }
})();

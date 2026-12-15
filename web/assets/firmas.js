/* =============================================================================
 * Firmas: a mano (dedo, lápiz o mouse) o electrónica con la cuenta.
 * La usan el consolidado del estudiante, el libro de actas y firmar.html.
 *   Firmas.pedirManuscrita({ titulo, nombre }) → Promise<{ tipo, nombre, imagen, fecha } | null>
 *   Firmas.electronica({ rol, contexto })       → Promise<{ tipo, nombre, cargo, fecha, codigo } | null>
 *   Firmas.sello(firma)                          → HTML de la firma para pantalla e impresión
 * ========================================================================== */
(function () {
  'use strict';

  var esc = function (v) { return window.Suite ? Suite.esc(v) : String(v == null ? '' : v); };

  function fechaHora(iso) {
    var d = new Date(iso);
    if (isNaN(d)) return '';
    return d.toLocaleDateString('es-CO') + ' ' + d.toLocaleTimeString('es-CO', { hour: '2-digit', minute: '2-digit' });
  }

  function codigo(texto) {
    try {
      return crypto.subtle.digest('SHA-256', new TextEncoder().encode(texto)).then(function (buf) {
        var hex = Array.prototype.map.call(new Uint8Array(buf), function (b) { return ('0' + b.toString(16)).slice(-2); }).join('').toUpperCase();
        return hex.slice(0, 4) + '-' + hex.slice(4, 8) + '-' + hex.slice(8, 12);
      });
    } catch (e) {
      return Promise.resolve(Math.random().toString(36).slice(2, 10).toUpperCase());
    }
  }

  // ---------------------------------------------------------------- firma a mano
  var modal = null;
  function crearModal() {
    if (modal) return modal;
    var el = document.createElement('div');
    el.className = 'suite-firma';
    el.hidden = true;
    el.innerHTML =
      '<div class="suite-firma__caja" role="dialog" aria-modal="true" aria-labelledby="suiteFirmaTitulo">' +
        '<div class="suite-firma__cab"><div><h3 id="suiteFirmaTitulo">✍️ Firmar a mano</h3><p data-sub></p></div>' +
          '<button type="button" data-cerrar aria-label="Cerrar">✕</button></div>' +
        '<label class="suite-firma__etq" for="suiteFirmaNombre">Nombre de quien firma</label>' +
        '<input id="suiteFirmaNombre" type="text" autocomplete="name" />' +
        '<p class="suite-firma__etq">Firme dentro del recuadro (con el dedo, lápiz o mouse)</p>' +
        '<canvas width="520" height="170"></canvas>' +
        '<p class="suite-firma__error" hidden></p>' +
        '<div class="suite-firma__pie"><button type="button" data-borrar>Borrar trazo</button>' +
          '<span><button type="button" data-cerrar>Cancelar</button><button type="button" data-guardar class="suite-firma__ok">Guardar firma</button></span></div>' +
      '</div>';
    document.body.appendChild(el);
    var canvas = el.querySelector('canvas');
    var ctx = canvas.getContext('2d');
    var dibujando = false;
    modal = { el: el, canvas: canvas, ctx: ctx, firmado: false, resolver: null };
    function punto(e) {
      var r = canvas.getBoundingClientRect();
      return { x: (e.clientX - r.left) * (canvas.width / r.width), y: (e.clientY - r.top) * (canvas.height / r.height) };
    }
    canvas.addEventListener('pointerdown', function (e) {
      dibujando = true;
      try { canvas.setPointerCapture(e.pointerId); } catch (er) {}
      var p = punto(e); ctx.beginPath(); ctx.moveTo(p.x, p.y);
    });
    canvas.addEventListener('pointermove', function (e) {
      if (!dibujando) return;
      var p = punto(e);
      ctx.lineWidth = 2.6; ctx.lineCap = 'round'; ctx.lineJoin = 'round'; ctx.strokeStyle = '#0f172a';
      ctx.lineTo(p.x, p.y); ctx.stroke(); modal.firmado = true;
    });
    ['pointerup', 'pointercancel', 'pointerleave'].forEach(function (ev) { canvas.addEventListener(ev, function () { dibujando = false; }); });
    function cerrar(valor) {
      el.hidden = true;
      if (modal.resolver) { var r = modal.resolver; modal.resolver = null; r(valor); }
    }
    el.querySelectorAll('[data-cerrar]').forEach(function (b) { b.addEventListener('click', function () { cerrar(null); }); });
    el.addEventListener('keydown', function (e) { if (e.key === 'Escape') cerrar(null); });
    el.querySelector('[data-borrar]').addEventListener('click', function () {
      ctx.clearRect(0, 0, canvas.width, canvas.height); modal.firmado = false;
    });
    el.querySelector('[data-guardar]').addEventListener('click', function () {
      var nombre = el.querySelector('#suiteFirmaNombre').value.trim();
      var err = el.querySelector('.suite-firma__error');
      if (!nombre || !modal.firmado) {
        err.textContent = !nombre ? 'Escriba el nombre de quien firma.' : 'Dibuje la firma dentro del recuadro.';
        err.hidden = false;
        return;
      }
      cerrar({ tipo: 'manuscrita', nombre: nombre, imagen: canvas.toDataURL('image/png'), fecha: new Date().toISOString() });
    });
    return modal;
  }

  function pedirManuscrita(opciones) {
    opciones = opciones || {};
    var m = crearModal();
    m.ctx.clearRect(0, 0, m.canvas.width, m.canvas.height);
    m.firmado = false;
    m.el.querySelector('[data-sub]').textContent = opciones.titulo || '';
    var inp = m.el.querySelector('#suiteFirmaNombre');
    inp.value = opciones.nombre || '';
    inp.readOnly = Boolean(opciones.nombreFijo);
    m.el.querySelector('.suite-firma__error').hidden = true;
    m.el.hidden = false;
    setTimeout(function () { (inp.value ? m.canvas : inp).focus(); }, 30);
    return new Promise(function (resolve) { m.resolver = resolve; });
  }

  // ---------------------------------------------------------------- firma electrónica
  function electronica(opciones) {
    opciones = opciones || {};
    var s = window.Suite && Suite.sesion();
    if (!s || !s.nombre) {
      if (window.Suite) Suite.aviso('Inicie sesión con su cuenta para firmar electrónicamente.', 'alerta');
      return Promise.resolve(null);
    }
    var cargo = s.cargo || (Suite.ROLES[s.rol] ? Suite.ROLES[s.rol].corto : '');
    if (!confirm('¿Firmar electrónicamente como ' + s.nombre + (cargo ? ' (' + cargo + ')' : '') +
      (opciones.rol ? ' en "' + opciones.rol + '"' : '') + '?\n\nQuedan registrados su nombre, la fecha y la hora.')) return Promise.resolve(null);
    var fecha = new Date().toISOString();
    return codigo([Suite.colegioId(), opciones.contexto || '', opciones.rol || '', s.nombre, fecha].join('|')).then(function (c) {
      return { tipo: 'electronica', nombre: s.nombre, cargo: cargo, usuario_id: s.id || null, fecha: fecha, codigo: c };
    });
  }

  // ---------------------------------------------------------------- cómo se ve
  function sello(firma) {
    if (!firma) return '';
    if (firma.tipo === 'manuscrita' || (!firma.tipo && firma.imagen)) {
      return /^data:image\/png;base64,/.test(firma.imagen || '')
        ? '<img src="' + firma.imagen + '" alt="Firma de ' + esc(firma.nombre) + '" class="suite-firma__img" />' : '';
    }
    if (firma.tipo === 'electronica') {
      return '<div class="suite-firma__sello"><b>✔ FIRMADO ELECTRÓNICAMENTE</b>' +
        '<span>' + esc(firma.nombre || firma.firmado_por) + (firma.cargo ? ' · ' + esc(firma.cargo) : '') + '</span>' +
        '<span>' + esc(fechaHora(firma.fecha)) + (firma.codigo ? ' · Cód. <code>' + esc(firma.codigo) + '</code>' : '') + '</span></div>';
    }
    return '';
  }

  window.Firmas = { pedirManuscrita: pedirManuscrita, electronica: electronica, sello: sello, codigo: codigo, fechaHora: fechaHora };
})();

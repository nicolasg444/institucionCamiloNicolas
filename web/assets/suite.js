/* =============================================================================
 * SUITE ESCOLAR — Núcleo compartido (sesión única, permisos, barra común, datos)
 * Se carga en TODAS las páginas, después de config.js.
 *
 *  - Un solo inicio de sesión (index.html). Los módulos ya no piden PIN.
 *  - Cada módulo declara qué perfiles lo pueden abrir (MODULOS) y llama a
 *    Suite.integrar({...}) para entrar automáticamente con el perfil activo.
 *  - Datos maestros compartidos: estudiantes (core_estudiantes), cursos,
 *    docentes, año lectivo y periodos (config.js).
 * ========================================================================== */
(function () {
  'use strict';

  var CFG = window.SUITE_CONFIG || {};
  var CLAVE_SESION = 'suite_sesion_v1';
  var PORTAL = 'index.html';

  // ---------------------------------------------------------------------------
  // Perfiles institucionales
  // ---------------------------------------------------------------------------
  var ROLES = {
    directivo:   { etiqueta: 'Rectoría · Coordinación · Secretaría', corto: 'Directivo' },
    orientacion: { etiqueta: 'Orientación Escolar', corto: 'Orientación' },
    docente:     { etiqueta: 'Docente · Director de grupo', corto: 'Docente' },
    acudiente:   { etiqueta: 'Familia · Acudiente', corto: 'Familia' },
    estudiante:  { etiqueta: 'Estudiante', corto: 'Estudiante' }
  };

  // ---------------------------------------------------------------------------
  // Registro único de módulos (lo usan el portal y la protección de cada página)
  // ---------------------------------------------------------------------------
  var GRUPOS = [
    'Gestión institucional',
    'Gestión académica',
    'Convivencia e inclusión',
    'Familias y comunicación'
  ];

  var MODULOS = [
    { codigo: 'DIR', archivo: 'directorio.html', grupo: GRUPOS[0], icono: 'users',
      titulo: 'Directorio de estudiantes', descripcion: 'Matrícula SIMAT: la base de estudiantes que alimenta toda la plataforma.',
      roles: ['directivo', 'orientacion'] },
    { codigo: 'USR', archivo: 'usuarios.html', grupo: GRUPOS[0], icono: 'key',
      titulo: 'Usuarios y accesos', descripcion: 'Cuentas del personal, estudiantes con acceso para sus familias y contraseñas.',
      roles: ['directivo'] },
    { codigo: 'HOR', archivo: 'horarios.html', grupo: GRUPOS[0], icono: 'clock',
      titulo: 'Horarios', descripcion: 'Horario semanal por docente, curso y aula sin cruces, y qué docentes están libres a cada hora.',
      // Rectoría / coordinación lo arman; docentes y orientación solo lo consultan (no pueden editar)
      roles: ['directivo', 'orientacion', 'docente'] },
    { codigo: 'CAR', archivo: 'cartera.html', grupo: GRUPOS[0], icono: 'wallet',
      titulo: 'Cartera y pagos', descripcion: 'Estados de cuenta, mensualidades y registro de pagos.',
      // Oculto por ahora (el módulo sigue en la plataforma; quite esta línea para mostrarlo de nuevo)
      oculto: true,
      roles: ['directivo', 'acudiente'] },
    { codigo: 'CAL', archivo: 'calendario.html', grupo: GRUPOS[0], icono: 'calendar',
      titulo: 'Calendario institucional', descripcion: 'Cronograma anual por periodos con exportación a Excel.',
      roles: ['directivo', 'orientacion', 'docente', 'acudiente'] },
    { codigo: 'ACT', archivo: 'actas.html', grupo: GRUPOS[0], icono: 'file',
      titulo: 'Libro de actas', descripcion: 'Actas de consejos, comités y áreas con compromisos y firmas.',
      roles: ['directivo', 'orientacion', 'docente'] },

    { codigo: 'ASI', archivo: 'sigae.html', grupo: GRUPOS[1], icono: 'check',
      titulo: 'Asistencia', descripcion: 'Llamado a lista por curso y asignatura, retardos y excusas.',
      roles: ['directivo', 'orientacion', 'docente'] },
    { codigo: 'NOT', archivo: 'notas.html', grupo: GRUPOS[1], icono: 'grade',
      titulo: 'Notas y boletines', descripcion: 'Calificación por desempeños (saber, hacer, ser) y boletín en PDF.',
      roles: ['directivo', 'docente', 'acudiente'] },
    { codigo: 'CUR', archivo: 'curriculo.html', grupo: GRUPOS[1], icono: 'book',
      titulo: 'Planeación curricular', descripcion: 'Malla curricular, plan de área y secuencias didácticas.',
      roles: ['directivo', 'docente'] },
    { codigo: 'EVA', archivo: 'evaluaciones.html', grupo: GRUPOS[1], icono: 'clipboard', publico: true,
      titulo: 'Evaluaciones y evaluaciones tipo Saber', descripcion: 'Pruebas por competencias en línea con resultados automáticos.',
      roles: ['directivo', 'docente'] },
    { codigo: 'EST', archivo: 'analizador.html', grupo: GRUPOS[1], icono: 'chart',
      titulo: 'Analítica académica', descripcion: 'Consolidados por periodo, promedios, riesgo por curso e informe académico.',
      roles: ['directivo', 'orientacion', 'docente'] },
    { codigo: 'AUL', archivo: 'aula.html', grupo: GRUPOS[1], icono: 'book',
      titulo: 'Aula virtual', descripcion: 'Publique tareas, materiales y anuncios por curso; reciba entregas y califique con comentarios.',
      roles: ['directivo', 'docente'] },
    { codigo: 'ALU', archivo: 'estudiante.html', grupo: GRUPOS[1], icono: 'book',
      titulo: 'Mi aula', descripcion: 'Materias, tareas, evaluaciones y notas del estudiante.',
      roles: ['estudiante'] },
    { codigo: 'COM', archivo: 'comisiones.html', grupo: GRUPOS[1], icono: 'team',
      titulo: 'Comisiones de evaluación', descripcion: 'Análisis por curso, planes de mejoramiento y actas (Decreto 1290).',
      roles: ['directivo', 'docente'] },
    { codigo: 'CON', archivo: 'consolidado.html', grupo: GRUPOS[1], icono: 'file',
      titulo: 'Consolidado del estudiante', descripcion: 'Cómo va un estudiante en lo académico y en convivencia hasta el periodo elegido, listo para imprimir.',
      roles: ['directivo', 'orientacion'] },
    { codigo: 'MEN', archivo: 'menciones.html', grupo: GRUPOS[1], icono: 'award',
      titulo: 'Menciones de honor', descripcion: 'Diseño e impresión de reconocimientos por periodo.',
      roles: ['directivo', 'docente'] },

    { codigo: 'PIAR', archivo: 'piar.html', grupo: GRUPOS[2], icono: 'heart',
      titulo: 'PIAR e inclusión', descripcion: 'Anexos del Decreto 1421, ajustes razonables, DUA y firma de la familia.',
      roles: ['directivo', 'orientacion', 'docente', 'acudiente'] },
    { codigo: 'REM', archivo: 'remisiones.html', grupo: GRUPOS[2], icono: 'inbox',
      titulo: 'Remisiones a Orientación', descripcion: 'Estudiantes remitidos a orientación: recibir, hacer seguimiento y cerrar cada caso.',
      roles: ['directivo', 'orientacion'] },
    { codigo: 'SAT', archivo: 'alerta.html', grupo: GRUPOS[2], icono: 'alert',
      titulo: 'Alertas tempranas', descripcion: 'Índice de riesgo de deserción a partir de notas, asistencia y convivencia.',
      roles: ['directivo', 'orientacion'] },
    { codigo: '1620', archivo: 'ley1620.html', grupo: GRUPOS[2], icono: 'scale',
      titulo: 'Convivencia · Ley 1620', descripcion: 'Ruta de atención, situaciones tipo II y III y comité de convivencia.',
      roles: ['directivo', 'orientacion'] },
    { codigo: 'OBS', archivo: 'observador.html', grupo: GRUPOS[2], icono: 'notebook',
      titulo: 'Observador del estudiante', descripcion: 'Seguimiento, descargos, compromisos y firmas por curso.',
      roles: ['directivo', 'orientacion', 'docente', 'acudiente'] },

    { codigo: 'MSG', archivo: 'conectaescolar.html', grupo: GRUPOS[3], icono: 'message',
      titulo: 'Comunicados a familias', descripcion: 'Circulares y mensajes con confirmación de lectura.',
      roles: ['directivo', 'docente', 'acudiente'] },
    { codigo: 'ENC', archivo: 'caracterizacion.html', grupo: GRUPOS[3], icono: 'form', publico: true,
      titulo: 'Caracterización estudiantil', descripcion: 'Encuesta de contexto familiar, salud y conectividad.',
      roles: ['directivo', 'orientacion', 'acudiente'] }
  ];

  // ---------------------------------------------------------------------------
  // Utilidades
  // ---------------------------------------------------------------------------
  function esc(v) {
    return String(v == null ? '' : v)
      .replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;')
      .replace(/"/g, '&quot;').replace(/'/g, '&#39;');
  }

  function paginaActual() {
    var p = (location.pathname.split('/').pop() || '').toLowerCase();
    if (!p) return PORTAL;
    return p.endsWith('.html') ? p : p + '.html'; // admite URLs "limpias" de Netlify/Cloudflare
  }

  function moduloActual() {
    var p = paginaActual();
    for (var i = 0; i < MODULOS.length; i++) if (MODULOS[i].archivo === p) return MODULOS[i];
    return null;
  }

  function hex(buf) {
    return Array.prototype.map.call(new Uint8Array(buf), function (b) { return ('0' + b.toString(16)).slice(-2); }).join('');
  }

  function hashClave(clave, salt) {
    var enc = new TextEncoder();
    return crypto.subtle.importKey('raw', enc.encode(clave), 'PBKDF2', false, ['deriveBits'])
      .then(function (material) {
        return crypto.subtle.deriveBits(
          { name: 'PBKDF2', hash: 'SHA-256', salt: enc.encode(salt), iterations: 150000 },
          material, 256);
      })
      .then(hex);
  }

  function compararSeguro(a, b) {
    if (a.length !== b.length) return false;
    var r = 0;
    for (var i = 0; i < a.length; i++) r |= a.charCodeAt(i) ^ b.charCodeAt(i);
    return r === 0;
  }

  function normalizarTexto(s) {
    return String(s || '').trim().replace(/\s+/g, ' ');
  }

  // ---------------------------------------------------------------------------
  // Base de datos compartida
  // ---------------------------------------------------------------------------
  function db() {
    return typeof window.initSuiteSupabase === 'function' ? window.initSuiteSupabase() : null;
  }

  /** Estudiante normalizado: un solo formato para todos los módulos. */
  function normalizarEstudiante(e) {
    var apellidos = normalizarTexto(e.apellidos).toUpperCase();
    var nombres = normalizarTexto(e.nombres).toUpperCase();
    var completo = normalizarTexto(e.nombre_completo || (apellidos + ' ' + nombres)).toUpperCase();
    var curso = String(e.curso || '').trim();
    return {
      id: e.id,
      documento: String(e.documento || '').trim(),
      tipo_doc: e.tipo_doc || 'TI',
      apellidos: apellidos,
      nombres: nombres,
      nombre_completo: completo,
      curso: curso,
      grado: String(e.grado || gradoDeCurso(curso)),
      jornada: e.jornada || 'Mañana',
      acudiente_nombre: e.acudiente_nombre || '',
      acudiente_telefono: e.acudiente_tel || e.acudiente_telefono || '',
      acudiente_correo: e.acudiente_correo || '',
      tiene_piar: e.tiene_piar === true,
      estado: e.estado || e.estado_matricula || 'Activo'
    };
  }

  // Número de grado de un curso escrito de cualquier forma:
  // '701', '0701', '7-1', '7 - 01', '7°1', '7.1', '7A' -> '7'; '1102', '11-2' -> '11'. '' si no se deduce.
  function numeroGradoCurso(curso) {
    var t = String(curso || '').trim();
    var m = t.match(/^(\d{1,2})\s*[-–._°º\/ ]\s*[0-9A-Za-z]{1,2}$/) || t.match(/^(\d{1,2})\s*[A-Za-z]$/);
    if (m) return String(parseInt(m[1], 10));
    var c = t.replace(/\D/g, '');
    if (c.length >= 3) return String(parseInt(c.slice(0, c.length - 2), 10));
    return '';
  }
  function gradoDeCurso(curso) {
    return numeroGradoCurso(curso) || String(curso || '').replace(/\D/g, '');
  }

  /** Nombre del grado como lo usa la carga académica: '703' -> 'Séptimo (7°)'. '' si no se deduce. */
  var NOMBRES_GRADO = ['Transición', 'Primero (1°)', 'Segundo (2°)', 'Tercero (3°)', 'Cuarto (4°)', 'Quinto (5°)',
    'Sexto (6°)', 'Séptimo (7°)', 'Octavo (8°)', 'Noveno (9°)', 'Décimo (10°)', 'Undécimo (11°)'];
  function etiquetaGrado(curso) {
    var g = numeroGradoCurso(curso);
    if (g === '') return '';
    var n = parseInt(g, 10);
    return (n >= 0 && n <= 11) ? NOMBRES_GRADO[n] : '';
  }

  /** Clave para comparar nombres: sin tildes, sin mayúsculas y sin espacios de más. */
  function claveTexto(s) {
    return String(s || '').normalize('NFD').replace(/[\u0300-\u036f]/g, '')
      .toLowerCase().replace(/\s+/g, ' ').trim();
  }

  /** Clave de grado: "Séptimo (7°)", "7", "Septimo" y "grado 7" dan la misma clave ("7"). */
  var PALABRAS_GRADO = { transicion: '0', prejardin: 'pj', jardin: 'j', primero: '1', segundo: '2', tercero: '3',
    cuarto: '4', quinto: '5', sexto: '6', septimo: '7', octavo: '8', noveno: '9', decimo: '10',
    undecimo: '11', once: '11' };
  function claveGrado(g) {
    var t = claveTexto(g);
    var num = t.match(/\d+/);
    if (num) return String(parseInt(num[0], 10));
    var palabras = Object.keys(PALABRAS_GRADO).sort(function (a, b) { return b.length - a.length; });
    for (var i = 0; i < palabras.length; i++) if (t.indexOf(palabras[i]) >= 0) return PALABRAS_GRADO[palabras[i]];
    return t;
  }

  /**
   * Caracterización de los estudiantes: { documento: registro más reciente }.
   * La usan Notas y Analítica para mostrar quién es cada estudiante.
   */
  // ---------------------------------------------------------------------------
  // Remisiones a Orientación (tabla orientacion_remisiones · supabase/04_remisiones.sql)
  // ---------------------------------------------------------------------------
  var TABLA_REMISIONES = 'orientacion_remisiones';
  /** ¿El error indica que la tabla de remisiones aún no se creó en la base de datos? */
  function faltaTablaRemisiones(error) {
    if (!error || error.code === '42501' || /row-level security/i.test(error.message || '')) return false;
    return error.code === 'PGRST205' || error.code === '42P01' || /orientacion_remisiones/.test(error.message || '');
  }
  /** Remite un estudiante a Orientación. datos: { documento, nombre, curso, motivo, descripcion, prioridad, origen, nivel, indice } */
  function remitirAOrientacion(datos) {
    var cliente = db();
    if (!cliente) return Promise.reject(new Error('Sin conexión con la base de datos institucional.'));
    var s = sesion() || {};
    var fila = {
      colegio_id: colegioId(),
      documento: String(datos.documento || '').trim(),
      estudiante_nombre: String(datos.nombre || '').trim().toUpperCase(),
      curso: String(datos.curso || '').trim(),
      origen: datos.origen || 'Alertas tempranas',
      nivel_riesgo: datos.nivel || null,
      indice_riesgo: datos.indice == null || datos.indice === '' ? null : Number(datos.indice),
      motivo: String(datos.motivo || '').trim(),
      descripcion: String(datos.descripcion || '').trim(),
      prioridad: datos.prioridad || 'Normal',
      remitido_por: s.nombre || '',
      cargo_remitente: s.cargo || (ROLES[s.rol] ? ROLES[s.rol].corto : ''),
      estado: 'Nueva',
      seguimiento: []
    };
    if (!fila.documento || !fila.motivo) return Promise.reject(new Error('Falta el estudiante o el motivo de la remisión.'));
    // Docentes y directores de grupo pueden remitir, pero no leer las remisiones (son confidenciales)
    var puedeLeer = s.rol === 'directivo' || s.rol === 'orientacion';
    var consulta = cliente.from(TABLA_REMISIONES).insert([fila]);
    if (puedeLeer) consulta = consulta.select();
    return consulta.then(function (r) {
      if (r.error) {
        var sinPermiso = r.error.code === '42501' || /row-level security/i.test(r.error.message || '');
        var e = new Error(faltaTablaRemisiones(r.error)
          ? 'Las remisiones aún no están activadas en la base de datos: falta ejecutar supabase/04_remisiones.sql en Supabase (1 minuto).'
          : sinPermiso
            ? 'Su perfil todavía no puede enviar remisiones: falta ejecutar supabase/05_firmas_y_remisiones_docentes.sql en Supabase (1 minuto).'
            : r.error.message);
        e.faltaTabla = faltaTablaRemisiones(r.error);
        throw e;
      }
      return (r.data || [])[0] || fila;
    });
  }

  // ---------------------------------------------------------------------------
  // Notificaciones (campanita): actas por firmar, comunicados, mensajes, remisiones
  // Tabla suite_notificaciones · supabase/06_notificaciones_y_firmas.sql
  // ---------------------------------------------------------------------------
  var notifDisponible = true;
  function notificaciones(limite) {
    var s = sesion();
    if (!notifDisponible || !s || s.modo !== 'cuentas') return Promise.resolve(null);
    return llamar('suite_mis_notificaciones', { p_limite: limite || 30 }).catch(function (e) {
      // Base sin la función (falta 06): la campanita no se muestra
      if (/suite_mis_notificaciones|schema cache|Could not find the function/i.test(e.message || '')) notifDisponible = false;
      return null;
    });
  }
  function marcarNotificaciones(ids) {
    return llamar('suite_notificaciones_leidas', { p_ids: ids && ids.length ? ids : null }).catch(function () { return 0; });
  }
  function enlaceNotificacion(e) {
    return /^[a-z0-9_-]+\.html(\?[A-Za-z0-9_=&%.-]*)?$/.test(String(e || '')) ? e : '';
  }
  function haceCuanto(iso) {
    var d = new Date(iso), seg = Math.max(0, (Date.now() - d.getTime()) / 1000);
    if (isNaN(seg)) return '';
    if (seg < 60) return 'ahora';
    if (seg < 3600) return 'hace ' + Math.round(seg / 60) + ' min';
    if (seg < 86400) return 'hace ' + Math.round(seg / 3600) + ' h';
    if (seg < 7 * 86400) return 'hace ' + Math.round(seg / 86400) + ' d';
    return d.toLocaleDateString('es-CO', { day: 'numeric', month: 'short' });
  }
  var ICONO_NOTIF = { firma: '✍️', comunicado: '📢', mensaje: '💬', remision: '📨', general: '🔔' };

  /** Pone la campanita dentro de "contenedor" y la mantiene al día. */
  function montarCampana(contenedor) {
    var s = sesion();
    if (!contenedor || !s || s.modo !== 'cuentas' || contenedor.dataset.campana) return;
    contenedor.dataset.campana = '1';
    contenedor.classList.add('suite-campana');
    contenedor.hidden = true;
    contenedor.innerHTML =
      '<button type="button" class="suite-campana__boton" aria-haspopup="true" aria-expanded="false" title="Notificaciones">' +
        '<svg viewBox="0 0 24 24" width="18" height="18" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><path d="M6 8a6 6 0 0 1 12 0c0 7 3 9 3 9H3s3-2 3-9"/><path d="M10.3 21a1.94 1.94 0 0 0 3.4 0"/></svg>' +
        '<span class="suite-campana__num" hidden></span>' +
      '</button>' +
      '<div class="suite-campana__panel" hidden>' +
        '<div class="suite-campana__cab"><strong>Notificaciones</strong><button type="button" data-leer-todas>Marcar todas como leídas</button></div>' +
        '<div class="suite-campana__lista"></div>' +
      '</div>';
    var boton = contenedor.querySelector('.suite-campana__boton');
    var num = contenedor.querySelector('.suite-campana__num');
    var panel = contenedor.querySelector('.suite-campana__panel');
    var lista = contenedor.querySelector('.suite-campana__lista');
    var items = [];

    function pintar(d) {
      if (!d) return;
      contenedor.hidden = false;
      items = d.items || [];
      var n = Number(d.sin_leer) || 0;
      num.hidden = !n;
      num.textContent = n > 99 ? '99+' : String(n);
      boton.title = n ? n + (n === 1 ? ' notificación sin leer' : ' notificaciones sin leer') : 'Notificaciones';
      lista.innerHTML = items.length ? items.map(function (x) {
        return '<button type="button" class="suite-campana__item' + (x.leida_en ? '' : ' suite-campana__item--nueva') + '" data-id="' + esc(x.id) + '">' +
          '<span class="suite-campana__icono">' + (ICONO_NOTIF[x.categoria] || ICONO_NOTIF.general) + '</span>' +
          '<span class="suite-campana__texto"><strong>' + esc(x.titulo) + '</strong>' +
          (x.mensaje ? '<span>' + esc(x.mensaje) + '</span>' : '') +
          '<small>' + esc(haceCuanto(x.created_at)) + (x.creada_por ? ' · ' + esc(x.creada_por) : '') + '</small></span></button>';
      }).join('') : '<p class="suite-campana__vacio">No tiene notificaciones.</p>';
      try { document.dispatchEvent(new CustomEvent('suite:notificaciones', { detail: d })); } catch (e) {}
    }
    function cargar() { return notificaciones(30).then(pintar); }
    function abrir(sino) {
      panel.hidden = !sino;
      boton.setAttribute('aria-expanded', sino ? 'true' : 'false');
    }
    boton.addEventListener('click', function (ev) { ev.stopPropagation(); abrir(panel.hidden); if (!panel.hidden) cargar(); });
    document.addEventListener('click', function (ev) { if (!contenedor.contains(ev.target)) abrir(false); });
    document.addEventListener('keydown', function (ev) { if (ev.key === 'Escape') abrir(false); });
    contenedor.querySelector('[data-leer-todas]').addEventListener('click', function () {
      marcarNotificaciones(null).then(cargar);
    });
    lista.addEventListener('click', function (ev) {
      var b = ev.target.closest('[data-id]');
      if (!b) return;
      var x = items.filter(function (i) { return String(i.id) === b.dataset.id; })[0];
      if (!x) return;
      var ir = enlaceNotificacion(x.enlace);
      var hecho = x.leida_en ? Promise.resolve() : marcarNotificaciones([x.id]);
      hecho.then(function () { if (ir) location.href = ir; else cargar(); });
    });
    cargar();
    setInterval(function () { if (!document.hidden) cargar(); }, 60000);
    document.addEventListener('visibilitychange', function () { if (!document.hidden) cargar(); });
  }

  function caracterizaciones() {
    var cliente = db();
    if (!cliente) return Promise.resolve({});
    return cliente.from('caracterizacion_estudiantes').select('*')
      .eq('colegio_id', colegioId()).order('created_at', { ascending: false })
      .then(function (r) {
        var mapa = {};
        (r.data || []).forEach(function (c) {
          var d = String(c.documento || '').trim();
          if (d && !mapa[d]) mapa[d] = c;
        });
        return mapa;
      }).catch(function () { return {}; });
  }

  var CAMPOS_CARACTERIZACION = [
    ['Edad', 'edad'], ['Barrio', 'barrio'], ['EPS', 'eps'],
    ['Diagnóstico / condición', 'diagnostico'], ['Observaciones de salud', 'obs_salud'],
    ['Estilos de aprendizaje', 'estilos_aprendizaje'], ['Área en la que se destaca', 'area_fuerte'],
    ['Área en la que necesita apoyo', 'area_debil'], ['Intereses', 'interes'],
    ['Tiempo de estudio en casa', 'tiempo_estudio'], ['Acompañamiento en casa', 'acompanamiento'],
    ['Internet', 'internet'], ['Dispositivo', 'dispositivo'], ['Desayuna antes de clase', 'desayuno'],
    ['Desplazamiento', 'desplazamiento'], ['Ha repetido grado', 'repitencia'],
    ['Convivencia', 'convivencia'], ['Socialización', 'socializacion'],
    ['Manejo emocional', 'manejo_emocional'], ['Situaciones de acoso', 'bullying'],
    ['Diligenciado por', 'diligenciado_por']
  ];

  /** Ventana con la caracterización de un estudiante (o aviso si no la tiene). */
  function mostrarCaracterizacion(registro, nombre) {
    var previo = document.getElementById('suite-caracterizacion');
    if (previo) previo.remove();
    var filas = registro ? CAMPOS_CARACTERIZACION.filter(function (c) {
      var v = registro[c[1]];
      return v !== null && v !== undefined && String(v).trim() !== '';
    }).map(function (c) {
      return '<tr><th style="text-align:left;padding:6px 10px;color:#475569;font-weight:600;width:42%;vertical-align:top">' + esc(c[0]) +
        '</th><td style="padding:6px 10px;color:#0f172a">' + esc(registro[c[1]]) + '</td></tr>';
    }).join('') : '';
    var cuerpo = registro
      ? '<table style="width:100%;border-collapse:collapse;font-size:13px">' + filas + '</table>' +
        '<p style="margin:10px 0 0;font-size:11px;color:#64748b">Registrada el ' +
        esc(new Date(registro.created_at).toLocaleDateString('es-CO')) + '. Úsela para ajustar la planeación y las estrategias en clase.</p>'
      : '<p style="font-size:13px;color:#334155;margin:0">Este estudiante aún no tiene caracterización. La familia puede diligenciarla desde ' +
        'su portal o el colegio desde el módulo <strong>Caracterización</strong> con el mismo documento.</p>';
    var fondo = document.createElement('div');
    fondo.id = 'suite-caracterizacion';
    fondo.setAttribute('role', 'dialog');
    fondo.setAttribute('aria-modal', 'true');
    fondo.style.cssText = 'position:fixed;inset:0;background:rgba(15,23,42,.55);z-index:9999;display:flex;align-items:center;justify-content:center;padding:16px';
    fondo.innerHTML =
      '<div style="background:#fff;border-radius:16px;max-width:560px;width:100%;max-height:88vh;overflow:auto;box-shadow:0 20px 50px rgba(0,0,0,.3);font-family:inherit">' +
        '<div style="display:flex;justify-content:space-between;align-items:flex-start;gap:12px;padding:16px 18px;border-bottom:1px solid #e2e8f0">' +
          '<div><p style="margin:0;font-size:11px;font-weight:700;letter-spacing:.06em;text-transform:uppercase;color:#0369a1">Caracterización del estudiante</p>' +
          '<p style="margin:2px 0 0;font-size:16px;font-weight:800;color:#0f172a">' + esc(nombre || (registro && registro.nombre) || '') + '</p></div>' +
          '<button type="button" data-cerrar style="border:0;background:#f1f5f9;border-radius:8px;padding:6px 10px;font-weight:700;cursor:pointer">Cerrar</button>' +
        '</div><div style="padding:14px 18px 18px">' + cuerpo + '</div></div>';
    fondo.addEventListener('click', function (e) {
      if (e.target === fondo || e.target.hasAttribute('data-cerrar')) fondo.remove();
    });
    document.body.appendChild(fondo);
  }

  /**
   * Carga académica del año (Notas): la fuente única de asignaturas, cursos y docentes
   * que usan Notas, Horarios y Evaluaciones.
   */
  function cargaAcademica() {
    var cliente = db();
    if (!cliente) return Promise.resolve([]);
    return cliente.from('notas_carga_academica').select('*')
      .eq('colegio_id', colegioId()).eq('anio', CFG.ANIO_LECTIVO)
      .then(function (r) { if (r.error) throw r.error; return r.data || []; });
  }

  /**
   * Docentes de la plataforma: cuentas con perfil docente (solo las ve un directivo)
   * más los nombres que ya tienen carga académica. Sin rectoría ni orientación.
   */
  function docentesPlataforma() {
    var s = sesion();
    var cuentas = (s && s.modo === 'cuentas')
      ? llamar('suite_admin_usuarios').then(function (us) {
          return (us || []).filter(function (u) { return u.tipo === 'personal' && u.rol === 'docente' && u.activo !== false; });
        }).catch(function () { return []; })
      : Promise.resolve([]);
    return Promise.all([cuentas, docentes()]).then(function (rs) {
      var set = {};
      rs[0].forEach(function (u) { var n = normalizarTexto(u.nombre); if (n) set[n.toUpperCase()] = { nombre: n, documento: u.documento || null, cuenta: true }; });
      rs[1].forEach(function (n) { if (n && !/sin asignar/i.test(n) && !set[n.toUpperCase()]) set[n.toUpperCase()] = { nombre: n, documento: null, cuenta: false }; });
      return Object.keys(set).sort(function (a, b) { return a.localeCompare(b, 'es'); }).map(function (k) { return set[k]; });
    });
  }

  var cacheEstudiantes = null;
  function estudiantes(opciones) {
    opciones = opciones || {};
    var cliente = db();
    if (!cliente) return Promise.resolve([]);
    if (cacheEstudiantes && !opciones.recargar) {
      return Promise.resolve(filtrarActivos(cacheEstudiantes, opciones));
    }
    return cliente.from('core_estudiantes').select('*')
      .eq('colegio_id', colegioId())
      .order('curso', { ascending: true })
      .then(function (res) {
        if (res.error) throw res.error;
        cacheEstudiantes = (res.data || []).map(normalizarEstudiante)
          .sort(function (a, b) { return a.curso.localeCompare(b.curso, 'es', { numeric: true }) || a.nombre_completo.localeCompare(b.nombre_completo, 'es'); });
        return filtrarActivos(cacheEstudiantes, opciones);
      });
  }
  function filtrarActivos(lista, opciones) {
    return opciones.incluirInactivos ? lista.slice() : lista.filter(function (e) { return e.estado === 'Activo'; });
  }

  function cursos() {
    return estudiantes().then(function (lista) {
      var set = {};
      lista.forEach(function (e) { if (e.curso) set[e.curso] = (set[e.curso] || 0) + 1; });
      return Object.keys(set).sort(function (a, b) { return a.localeCompare(b, 'es', { numeric: true }); })
        .map(function (c) { return { curso: c, grado: gradoDeCurso(c), total: set[c] }; });
    });
  }

  /** Nombres de docentes conocidos por la plataforma (carga académica + directores de grupo). */
  function docentes() {
    var cliente = db();
    if (!cliente) return Promise.resolve([]);
    return Promise.all([
      cliente.from('notas_carga_academica').select('docente_nombre').eq('colegio_id', colegioId()),
      cliente.from('obs_directores_grupo').select('docente_nombre')
    ]).then(function (rs) {
      var set = {};
      rs.forEach(function (r) {
        (r.data || []).forEach(function (x) { var n = normalizarTexto(x.docente_nombre); if (n) set[n.toUpperCase()] = n; });
      });
      return Object.keys(set).sort().map(function (k) { return set[k]; });
    }).catch(function () { return []; });
  }

  function colegioId() { return CFG.DEFAULT_COLEGIO_ID || 'colegio'; }

  // ---------------------------------------------------------------------------
  // Sesión única
  // ---------------------------------------------------------------------------
  function sesion() {
    try {
      var s = JSON.parse(localStorage.getItem(CLAVE_SESION) || 'null');
      if (!s || !s.rol || !ROLES[s.rol] || Date.now() > s.expira) {
        if (s) localStorage.removeItem(CLAVE_SESION);
        return null;
      }
      return s;
    } catch (e) {
      return null;
    }
  }

  function guardarSesion(datos) {
    var horas = Number(CFG.SESION_HORAS) || 10;
    var expira = Date.now() + horas * 3600 * 1000;
    if (datos.expiraServidor && datos.expiraServidor < expira) expira = datos.expiraServidor;
    var s = {
      modo: datos.modo || 'local',
      token: datos.token || null,
      usuario_id: datos.usuario_id || null,
      documento: datos.documento || '',
      cargo: datos.cargo || '',
      rol: datos.rol,
      nombre: datos.nombre,
      correo: datos.correo || '',
      colegio_id: colegioId(),
      estudiante: datos.estudiante || null,
      estudiantes: datos.estudiantes || (datos.estudiante ? [datos.estudiante] : []),
      inicio: Date.now(),
      expira: expira
    };
    localStorage.setItem(CLAVE_SESION, JSON.stringify(s));
    cacheEstudiantes = null;
    return s;
  }

  /** Busca al estudiante de una familia por documento (RPC segura si existe, si no consulta directa). */
  function buscarEstudianteFamilia(documento) {
    var cliente = db();
    if (!cliente) return Promise.reject(new Error('Sin conexión con la base de datos institucional.'));
    var doc = String(documento || '').trim();
    return cliente.rpc('suite_estudiante_familia', { p_colegio: colegioId(), p_documento: doc })
      .then(function (r) {
        if (!r.error) return (r.data && r.data[0]) ? normalizarEstudiante(r.data[0]) : null;
        return cliente.from('core_estudiantes').select('*')
          .eq('colegio_id', colegioId()).eq('documento', doc).limit(1)
          .then(function (r2) {
            if (r2.error) throw r2.error;
            return r2.data && r2.data[0] ? normalizarEstudiante(r2.data[0]) : null;
          });
      });
  }

  // ---------------------------------------------------------------------------
  // Modo de acceso: 'cuentas' (cada persona con su documento y contraseña) o
  // 'local' (contraseña por perfil, mientras no se instalen las cuentas).
  // ---------------------------------------------------------------------------
  var CLAVE_MODO = 'suite_modo_acceso';
  var cacheModo = null;
  var estadoInstalacion = null;

  function modoAcceso(forzar) {
    if (CFG.AUTH_MODE === 'local') return Promise.resolve('local');
    if (CFG.AUTH_MODE === 'cuentas') {
      // Instalación con cuentas: no hay que preguntar; el estado se consulta en segundo plano
      localStorage.setItem(CLAVE_MODO, 'cuentas');
      var cli = db();
      if (cli && !estadoInstalacion) cli.rpc('suite_estado', { p_colegio: colegioId() }).then(function (r) { if (!r.error) estadoInstalacion = r.data; });
      return Promise.resolve('cuentas');
    }
    if (cacheModo && !forzar) return Promise.resolve(cacheModo);
    var previo = localStorage.getItem(CLAVE_MODO) || 'local';
    var cliente = db();
    if (!cliente) return Promise.resolve(previo);
    var consulta = cliente.rpc('suite_estado', { p_colegio: colegioId() }).then(function (r) {
      var m = previo;
      if (!r.error && r.data && r.data.instalado) { m = 'cuentas'; estadoInstalacion = r.data; }
      else if (r.error && (r.error.code === 'PGRST202' || r.status === 404)) m = 'local';
      cacheModo = m;
      localStorage.setItem(CLAVE_MODO, m);
      return m;
    }, function () { return previo; });
    // Con internet lento no se deja la pantalla en blanco: se usa el último modo conocido
    var limite = new Promise(function (ok) { setTimeout(function () { ok(previo); }, 6000); });
    return Promise.race([consulta, limite]);
  }

  /** Llama una función de la base de datos y convierte su error en un mensaje claro. */
  function llamar(fn, args) {
    var cliente = db();
    if (!cliente) return Promise.reject(new Error('Sin conexión con la base de datos institucional.'));
    return cliente.rpc(fn, args || {}).then(function (r) {
      if (r.error) {
        var msg = r.error.message || '';
        if (/Failed to fetch|NetworkError/i.test(msg)) msg = 'Sin conexión a internet. Intente de nuevo.';
        throw new Error(msg || 'No fue posible completar la operación.');
      }
      if (r.data && r.data.error) throw new Error(r.data.error);
      return r.data;
    });
  }

  function guardarSesionCuentas(d) {
    if (!d || !d.token || !d.usuario) throw new Error('No fue posible iniciar sesión.');
    var ests = d.estudiantes || [];
    // Si la familia entró con el documento de un hijo(a), ese queda seleccionado
    if (d.estudiante_actual) {
      ests = ests.slice().sort(function (a, b) { return (b.documento === d.estudiante_actual) - (a.documento === d.estudiante_actual); });
    }
    return guardarSesion({
      modo: 'cuentas',
      token: d.token,
      usuario_id: d.usuario.id,
      documento: d.usuario.documento,
      cargo: d.usuario.cargo || '',
      rol: d.usuario.rol,
      nombre: d.usuario.nombre,
      correo: d.usuario.correo,
      estudiantes: ests,
      estudiante: ests[0] || null,
      expiraServidor: d.expira ? Date.parse(d.expira) : null
    });
  }

  var cuentas = {
    ingresar: function (tipo, documento, clave) {
      if (tipo === 'estudiante') {
        return llamar('suite_login_estudiante', { p_colegio: colegioId(), p_documento: String(documento || '').trim(), p_clave: clave })
          .catch(function (e) {
            if (/suite_login_estudiante|schema cache|Could not find the function/i.test(e.message || '')) {
              throw new Error('El ingreso de estudiantes aún no está activo en el colegio. Avise a coordinación.');
            }
            throw e;
          })
          .then(guardarSesionCuentas);
      }
      return llamar('suite_login', { p_colegio: colegioId(), p_tipo: tipo, p_documento: String(documento || '').trim(), p_clave: clave })
        .then(guardarSesionCuentas);
    },
    // Estudiante y acudiente que tenían contraseñas distintas: activan una sola con el código del estudiante
    estadoAcceso: function (documento) {
      return llamar('suite_estado_acceso', { p_colegio: colegioId(), p_documento: String(documento || '').trim() })
        .then(function (r) { return { activar: Boolean(r && r.activar) }; })
        .catch(function () { return { activar: false }; });
    },
    activarUnica: function (documento, codigo, clave, perfil) {
      return llamar('suite_activar_clave_unica', { p_colegio: colegioId(), p_documento: String(documento || '').trim(),
        p_codigo: String(codigo || '').trim(), p_clave: clave, p_perfil: perfil }).then(guardarSesionCuentas);
    },
    activar: function (tipo, documento, codigo, clave) {
      return llamar('suite_activar', { p_colegio: colegioId(), p_tipo: tipo, p_documento: String(documento || '').trim(),
        p_codigo: String(codigo || '').trim(), p_clave: clave }).then(guardarSesionCuentas);
    },
    verificarEstudiante: function (documento, codigo) {
      return llamar('suite_familia_verificar', { p_colegio: colegioId(), p_documento_estudiante: String(documento || '').trim(),
        p_codigo: String(codigo || '').trim() });
    },
    registrarFamilia: function (d) {
      return llamar('suite_familia_registrar', {
        p_colegio: colegioId(), p_documento_estudiante: d.documentoEstudiante, p_codigo: d.codigo,
        p_nombre: d.nombre, p_documento: d.documento, p_telefono: d.telefono, p_parentesco: d.parentesco, p_clave: d.clave,
        p_correo: d.correo || null
      }).then(guardarSesionCuentas);
    },
    agregarEstudiante: function (documento, codigo) {
      return llamar('suite_familia_agregar', { p_documento_estudiante: String(documento || '').trim(), p_codigo: String(codigo || '').trim() })
        .then(function (d) { return actualizarEstudiantesSesion(d && d.estudiantes, documento); });
    },
    recuperar: function (d) {
      return llamar('suite_recuperar_acceso', { p_colegio: colegioId(), p_codigo: String(d.codigo || '').trim(),
        p_documento: String(d.documento || '').trim(), p_nombre: d.nombre || '', p_clave: d.clave }).then(guardarSesionCuentas);
    },
    solicitarRestablecer: function (dato) {
      return llamar('suite_solicitar_restablecer', { p_colegio: colegioId(), p_dato: String(dato || '').trim() });
    },
    revisarRestablecer: function (token) {
      return llamar('suite_revisar_restablecer', { p_token: token });
    },
    restablecer: function (token, clave) {
      return llamar('suite_restablecer_clave', { p_token: token, p_clave: clave }).then(guardarSesionCuentas);
    },
    actualizarCorreo: function (correo) {
      return llamar('suite_actualizar_correo', { p_correo: correo }).then(function () {
        var s = sesion();
        if (s) { s.correo = String(correo || '').trim().toLowerCase(); localStorage.setItem(CLAVE_SESION, JSON.stringify(s)); }
      });
    },
    cambiarClave: function (actual, nueva) {
      return llamar('suite_cambiar_clave', { p_actual: actual, p_nueva: nueva });
    }
  };

  function actualizarEstudiantesSesion(lista, preferido) {
    var s = sesion();
    if (!s) return null;
    s.estudiantes = lista || [];
    var elegido = s.estudiantes.filter(function (e) { return e.documento === String(preferido || (s.estudiante && s.estudiante.documento) || ''); })[0];
    s.estudiante = elegido || s.estudiantes[0] || null;
    localStorage.setItem(CLAVE_SESION, JSON.stringify(s));
    return s;
  }

  /** Familias con varios hijos: cambia el estudiante que se consulta en todos los módulos. */
  function cambiarEstudiante(documento) {
    var s = sesion();
    if (!s || !s.estudiantes) return null;
    return actualizarEstudiantesSesion(s.estudiantes, documento);
  }

  /** En modo cuentas confirma con la base de datos que la sesión sigue vigente. */
  function verificarSesion() {
    var s = sesion();
    if (!s || s.modo !== 'cuentas') return Promise.resolve(s);
    return llamar('suite_mi_sesion').then(function (d) {
      if (!d || !d.usuario) {
        localStorage.removeItem(CLAVE_SESION);
        sessionStorage.setItem('suite_aviso_login', 'Su sesión terminó. Ingrese de nuevo.');
        irLogin();
        return null;
      }
      return actualizarEstudiantesSesion(d.estudiantes);
    }, function () { return s; });
  }

  /** Recarga periódica (reemplaza el tiempo real cuando la base de datos está protegida). */
  function refrescarCada(fn, ms) {
    return setInterval(function () { if (!document.hidden) { try { fn(); } catch (e) { /* siguiente ciclo */ } } }, ms || 30000);
  }

  /**
   * Inicia sesión.
   *  staff:     { rol, nombre, clave }            (modo local)
   *             { rol?, correo, clave }           (modo supabase)
   *  acudiente: { rol: 'acudiente', documento, clave }
   */
  function iniciarSesion(datos) {
    var rol = datos.rol;
    var clave = String(datos.clave || '');
    if (!ROLES[rol]) return Promise.reject(new Error('Seleccione un perfil válido.'));
    if (!clave) return Promise.reject(new Error('Escriba la contraseña.'));

    var validar = (CFG.AUTH_MODE === 'supabase') ? validarSupabase(datos) : validarLocal(rol, clave);

    return validar.then(function (perfil) {
      if (rol === 'acudiente') {
        if (!datos.documento) throw new Error('Escriba el documento del estudiante.');
        return buscarEstudianteFamilia(datos.documento).then(function (est) {
          if (!est) throw new Error('No encontramos un estudiante con ese documento. Verifique el número o comuníquese con Secretaría.');
          if (est.estado !== 'Activo') throw new Error('La matrícula de este estudiante no está activa. Comuníquese con Secretaría.');
          return guardarSesion({
            rol: 'acudiente',
            nombre: est.acudiente_nombre || ('Familia de ' + est.nombres),
            estudiante: { documento: est.documento, nombre: est.nombre_completo, curso: est.curso, grado: est.grado }
          });
        });
      }
      var nombre = normalizarTexto((perfil && perfil.nombre) || datos.nombre);
      if (!nombre || nombre.length < 3) throw new Error('Escriba su nombre completo (aparece en los registros que firme).');
      return guardarSesion({ rol: (perfil && perfil.rol) || rol, nombre: nombre, correo: perfil && perfil.correo });
    });
  }

  function validarLocal(rol, clave) {
    var cred = (CFG.CREDENCIALES || {})[rol];
    if (!cred) return Promise.reject(new Error('Este perfil no tiene contraseña configurada.'));
    if (!window.crypto || !crypto.subtle) {
      return Promise.reject(new Error('Abra la plataforma desde su dirección web (https). El navegador bloquea el cifrado en archivos locales.'));
    }
    return hashClave(clave, cred.salt).then(function (h) {
      if (!compararSeguro(h, cred.hash)) throw new Error('Contraseña incorrecta para el perfil seleccionado.');
      return null;
    });
  }

  function validarSupabase(datos) {
    var cliente = db();
    if (!cliente) return Promise.reject(new Error('Sin conexión con la base de datos institucional.'));
    var correo = datos.rol === 'acudiente' ? CFG.AUTH_CORREO_FAMILIAS : datos.correo;
    if (!correo) return Promise.reject(new Error('Escriba su correo institucional.'));
    return cliente.auth.signInWithPassword({ email: String(correo).trim().toLowerCase(), password: datos.clave })
      .then(function (r) {
        if (r.error) throw new Error('Correo o contraseña incorrectos.');
        return cliente.from('suite_usuarios').select('nombre, rol, activo, correo').eq('id', r.data.user.id).maybeSingle();
      })
      .then(function (p) {
        if (p.error || !p.data) throw new Error('Su cuenta no tiene un perfil asignado. Comuníquese con Coordinación.');
        if (p.data.activo === false) throw new Error('Su cuenta está desactivada.');
        if (datos.rol !== 'acudiente' && p.data.rol === 'acudiente') throw new Error('Esta cuenta es de familias.');
        return p.data;
      });
  }

  function cerrarSesion() {
    var s = sesion();
    var fin = function () {
      localStorage.removeItem(CLAVE_SESION);
      // Las familias vuelven a su propio ingreso (app de familias), no al del personal
      location.href = (s && (s.rol === 'acudiente' || s.rol === 'estudiante')) ? PORTAL + '?app=familias' : PORTAL;
    };
    var cliente = db();
    if (s && s.modo === 'cuentas' && cliente) {
      cliente.rpc('suite_cerrar_sesion').then(fin, fin);
    } else {
      fin();
    }
  }

  // App de familias / estudiantes: solo ven lo que les escriben el colegio y los docentes
  // (circulares, citaciones y comunicados). Para devolverles otro módulo, agregue su código aquí.
  var MODULOS_FAMILIAS = ['MSG'];
  // Estudiantes: su aula (materias, tareas, evaluaciones y notas)
  var MODULOS_ESTUDIANTES = ['ALU'];

  function puedeAbrir(modulo, s) {
    if (!modulo || !s || modulo.oculto || modulo.roles.indexOf(s.rol) === -1) return false;
    if (s.rol === 'acudiente' && MODULOS_FAMILIAS.indexOf(modulo.codigo) === -1) return false;
    if (s.rol === 'estudiante' && MODULOS_ESTUDIANTES.indexOf(modulo.codigo) === -1) return false;
    return true;
  }

  function irPortal() { location.href = PORTAL; }

  // ---------------------------------------------------------------------------
  // Barra superior común en cada módulo
  // ---------------------------------------------------------------------------
  function insertarBarra(modulo, s) {
    if (document.getElementById('suite-barra')) return;
    var barra = document.createElement('div');
    barra.id = 'suite-barra';
    barra.className = 'suite-barra';
    var usuario = s
      ? '<span class="suite-barra__usuario" title="' + esc(ROLES[s.rol].etiqueta) + '">' +
          '<span class="suite-barra__avatar">' + esc(iniciales(s.nombre)) + '</span>' +
          '<span class="suite-barra__nombre">' + esc(s.nombre) + '<small>' + esc(s.cargo || ROLES[s.rol].corto) +
          (s.estudiante && s.rol !== 'estudiante' && !(s.estudiantes && s.estudiantes.length > 1) ? ' · ' + esc(s.estudiante.nombre) + '' : (s.rol === 'estudiante' && s.estudiante ? ' · Curso ' + esc(s.estudiante.curso) : '')) + '</small></span>' +
          (s.estudiantes && s.estudiantes.length > 1
            ? '<select class="suite-barra__hijo" data-suite-hijo title="Estudiante">' + s.estudiantes.map(function (e) {
                return '<option value="' + esc(e.documento) + '"' + (s.estudiante && s.estudiante.documento === e.documento ? ' selected' : '') +
                  '>' + esc(e.nombre) + '</option>'; }).join('') + '</select>'
            : '') +
        '</span>' +
        '<button type="button" class="suite-barra__salir" data-suite-salir>Salir</button>'
      : '<a class="suite-barra__salir" href="' + PORTAL + '?volver=' + encodeURIComponent(paginaActual() + location.search) + '">Iniciar sesión</a>';
    // Línea de soporte por WhatsApp: solo personal del colegio (no familias ni estudiantes)
    var soporte = (s && s.rol !== 'acudiente' && s.rol !== 'estudiante' && CFG.SOPORTE_WHATSAPP)
      ? '<a class="suite-barra__soporte" target="_blank" rel="noopener" title="Escribir a la línea de soporte por WhatsApp" href="https://wa.me/' +
          esc(String(CFG.SOPORTE_WHATSAPP).replace(/\D/g, '')) + '?text=' +
          esc(encodeURIComponent((CFG.SOPORTE_MENSAJE || 'Hola, necesito ayuda con la plataforma.') + (modulo ? ' (Módulo: ' + modulo.titulo + ')' : ''))) + '">' +
          '<svg viewBox="0 0 24 24" width="15" height="15" fill="currentColor" aria-hidden="true"><path d="M12.04 2a9.9 9.9 0 0 0-8.5 15l-1.4 5.1 5.2-1.4A9.9 9.9 0 1 0 12.04 2zm0 18.1a8.2 8.2 0 0 1-4.2-1.2l-.3-.2-3.1.8.8-3-.2-.3a8.2 8.2 0 1 1 7 3.9zm4.5-6.1c-.2-.1-1.5-.7-1.7-.8s-.4-.1-.6.1-.7.8-.8 1-.3.2-.5.1a6.7 6.7 0 0 1-3.3-2.9c-.2-.4.2-.4.7-1.3.1-.2 0-.3 0-.4l-.8-1.8c-.2-.5-.4-.4-.6-.4h-.5a1 1 0 0 0-.7.3 3 3 0 0 0-.9 2.2 5.2 5.2 0 0 0 1.1 2.7 11.8 11.8 0 0 0 4.5 4c1.7.7 2.3.8 3.2.6a2.7 2.7 0 0 0 1.8-1.2 2.2 2.2 0 0 0 .1-1.2c0-.1-.2-.2-.4-.3z"/></svg>' +
          '<span>Línea de soporte</span></a>'
      : '';
    barra.innerHTML =
      '<div class="suite-barra__izq">' +
        (s && !(s.rol === 'estudiante' && paginaActual() === 'estudiante.html') ? '<a class="suite-barra__volver" href="' + (s.rol === 'estudiante' ? 'estudiante.html' : PORTAL + (s.rol === 'acudiente' ? '?cuenta=1' : '')) + '" title="' +
          (s.rol === 'acudiente' ? 'Datos del estudiante y de su cuenta' : s.rol === 'estudiante' ? 'Volver a mi aula' : 'Volver al portal') + '">' +
          '<svg viewBox="0 0 24 24" width="16" height="16" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><path d="M15 18l-6-6 6-6"/></svg>' +
          '<span>' + (s.rol === 'acudiente' ? 'Mi cuenta' : s.rol === 'estudiante' ? 'Mi aula' : 'Portal') + '</span></a>' : '') +
        '<span class="suite-barra__marca">' + esc(CFG.SIGLA_INSTITUCION || 'SE') + '</span>' +
        '<span class="suite-barra__titulo">' + esc(modulo ? modulo.titulo : 'Suite Escolar') + '</span>' +
      '</div>' +
      '<div class="suite-barra__der">' + (s && s.modo === 'cuentas' ? '<span data-suite-campana></span>' : '') + soporte + usuario + '</div>';
    document.body.insertBefore(barra, document.body.firstChild);
    var btn = barra.querySelector('[data-suite-salir]');
    if (btn) btn.addEventListener('click', cerrarSesion);
    montarCampana(barra.querySelector('[data-suite-campana]'));
    var hijo = barra.querySelector('[data-suite-hijo]');
    if (hijo) hijo.addEventListener('change', function () { cambiarEstudiante(hijo.value); location.reload(); });
  }

  function iniciales(nombre) {
    var p = normalizarTexto(nombre).split(' ').filter(Boolean);
    return ((p[0] || '?')[0] + (p[1] ? p[1][0] : '')).toUpperCase();
  }

  function mostrarSinPermiso(modulo, s) {
    // Una familia que abre otro módulo (enlace viejo, favorito) va directo a sus comunicados
    if (s && s.rol === 'acudiente') { location.replace('conectaescolar.html'); return; }
    if (s && s.rol === 'estudiante') { location.replace('estudiante.html'); return; }
    if (modulo && modulo.oculto) {
      document.body.innerHTML =
        '<div class="suite-sinpermiso">' +
          '<div class="suite-sinpermiso__tarjeta">' +
            '<div class="suite-sinpermiso__icono">!</div>' +
            '<h1>Módulo en preparación</h1>' +
            '<p><strong>' + esc(modulo.titulo) + '</strong> estará disponible próximamente.</p>' +
            '<a href="' + PORTAL + '" class="suite-boton">Volver al portal</a>' +
          '</div>' +
        '</div>';
      revelar();
      return;
    }
    document.body.innerHTML =
      '<div class="suite-sinpermiso">' +
        '<div class="suite-sinpermiso__tarjeta">' +
          '<div class="suite-sinpermiso__icono">!</div>' +
          '<h1>Módulo no disponible para su perfil</h1>' +
          '<p><strong>' + esc(modulo.titulo) + '</strong> no está habilitado para el perfil ' +
          '<strong>' + esc(ROLES[s.rol].corto) + '</strong>. Si cree que es un error, comuníquese con Coordinación.</p>' +
          '<a href="' + PORTAL + '" class="suite-boton">Volver al portal</a>' +
        '</div>' +
      '</div>';
    revelar();
  }

  function revelar() {
    document.documentElement.classList.remove('suite-cargando');
  }

  // ---------------------------------------------------------------------------
  // Integración de un módulo: entra automáticamente con el perfil de la sesión
  // ---------------------------------------------------------------------------
  /**
   * Suite.integrar({
   *   roles:   { directivo: 'admin', docente: 'docente', ... }  // perfil suite -> perfil del módulo
   *   entrar:  function (rolModulo, sesion) { ... }              // abre el módulo ya autenticado
   *   sinSesion: function () { ... }                             // (solo módulos públicos)
   *   salir:   ['logout', 'cerrarSesion']                        // funciones del módulo que ahora vuelven al portal
   * })
   */
  function integrar(opciones) {
    opciones = opciones || {};
    var modulo = moduloActual();
    var s = sesion();

    var ejecutar = function () {
      try {
        if (!s) {
          if (modulo && modulo.publico) {
            insertarBarra(modulo, null);
            if (typeof opciones.sinSesion === 'function') opciones.sinSesion();
            revelar();
            return;
          }
          irLogin();
          return;
        }
        if (s.modo !== 'cuentas' && localStorage.getItem(CLAVE_MODO) === 'cuentas') {
          localStorage.removeItem(CLAVE_SESION);
          irLogin();
          return;
        }
        if (modulo && !puedeAbrir(modulo, s)) {
          // Módulos públicos (p. ej. presentar una evaluación): una familia entra como cualquier visitante
          if (modulo.publico) {
            insertarBarra(modulo, s);
            if (typeof opciones.sinSesion === 'function') opciones.sinSesion();
            return;
          }
          mostrarSinPermiso(modulo, s);
          return;
        }
        verificarSesion();
        insertarBarra(modulo, s);
        (opciones.salir || []).forEach(function (fn) { window[fn] = irPortal; });
        var mapa = opciones.roles || {};
        var rolModulo = mapa[s.rol] || s.rol;
        if (typeof opciones.entrar === 'function') opciones.entrar(rolModulo, s);
      } catch (err) {
        console.error('[Suite] Error integrando el módulo:', err);
      } finally {
        revelar();
      }
    };

    if (document.readyState === 'loading') {
      document.addEventListener('DOMContentLoaded', ejecutar);
    } else {
      ejecutar();
    }
  }

  function irLogin() {
    location.replace(PORTAL + '?volver=' + encodeURIComponent(paginaActual() + location.search));
  }

  // ---------------------------------------------------------------------------
  // Avisos breves (reemplazo amable de alert para mensajes informativos)
  // ---------------------------------------------------------------------------
  function aviso(mensaje, tipo) {
    var cont = document.getElementById('suite-avisos');
    if (!cont) {
      cont = document.createElement('div');
      cont.id = 'suite-avisos';
      document.body.appendChild(cont);
    }
    var el = document.createElement('div');
    el.className = 'suite-aviso suite-aviso--' + (tipo || 'info');
    el.textContent = mensaje;
    cont.appendChild(el);
    setTimeout(function () { el.classList.add('suite-aviso--fuera'); }, 3600);
    setTimeout(function () { el.remove(); }, 4000);
  }

  // ---------------------------------------------------------------------------
  // Protección temprana: oculta el módulo hasta confirmar la sesión
  // ---------------------------------------------------------------------------
  (function proteger() {
    var modulo = moduloActual();
    if (!modulo) return;
    var s = sesion();
    if (!s && !modulo.publico) {
      irLogin();
      return;
    }
    document.documentElement.classList.add('suite-cargando');
    // Red de seguridad: si el módulo falla al integrarse, igual se muestra.
    setTimeout(revelar, 5000);
  })();

  // Las páginas de módulo reciben la capa de diseño común (assets/suite.css)
  if (moduloActual()) {
    var marcar = function () { document.body.classList.add('suite-modulo'); };
    if (document.body) marcar(); else document.addEventListener('DOMContentLoaded', marcar);
  }

  // Ícono institucional en todas las pestañas
  if (!document.querySelector('link[rel~="icon"]')) {
    var icono = document.createElement('link');
    icono.rel = 'icon';
    icono.type = 'image/svg+xml';
    icono.href = 'assets/icono.svg';
    document.head.appendChild(icono);
  }

  // Tipografía unificada para los módulos que usan Tailwind
  if (window.tailwind) {
    try {
      window.tailwind.config = {
        theme: { extend: { fontFamily: { sans: ['Inter', 'system-ui', '-apple-system', 'Segoe UI', 'Roboto', 'sans-serif'] } } }
      };
    } catch (e) { /* sin efecto */ }
  }

  // Cierre de sesión sincronizado entre pestañas
  window.addEventListener('storage', function (ev) {
    if (ev.key === CLAVE_SESION && !ev.newValue && moduloActual() && !moduloActual().publico) {
      location.href = PORTAL;
    }
  });

  // ---------------------------------------------------------------------------
  // API pública
  // ---------------------------------------------------------------------------
  window.Suite = {
    config: CFG,
    ROLES: ROLES,
    GRUPOS: GRUPOS,
    MODULOS: MODULOS,
    sesion: sesion,
    modoAcceso: modoAcceso,
    estadoInstalacion: function () { return estadoInstalacion; },
    cuentas: cuentas,
    llamar: llamar,
    cambiarEstudiante: cambiarEstudiante,
    verificarSesion: verificarSesion,
    refrescarCada: refrescarCada,
    tokenSuite: function () { var s = sesion(); return (s && s.token) || ''; },
    iniciarSesion: iniciarSesion,
    cerrarSesion: cerrarSesion,
    puedeAbrir: puedeAbrir,
    integrar: integrar,
    irPortal: irPortal,
    db: db,
    colegioId: colegioId,
    estudiantes: estudiantes,
    normalizarEstudiante: normalizarEstudiante,
    cursos: cursos,
    docentes: docentes,
    gradoDeCurso: gradoDeCurso,
    etiquetaGrado: etiquetaGrado,
    NOMBRES_GRADO: NOMBRES_GRADO,
    claveTexto: claveTexto,
    claveGrado: claveGrado,
    caracterizaciones: caracterizaciones,
    remitirAOrientacion: remitirAOrientacion,
    notificaciones: notificaciones,
    marcarNotificaciones: marcarNotificaciones,
    montarCampana: montarCampana,
    faltaTablaRemisiones: faltaTablaRemisiones,
    TABLA_REMISIONES: TABLA_REMISIONES,
    mostrarCaracterizacion: mostrarCaracterizacion,
    cargaAcademica: cargaAcademica,
    docentesPlataforma: docentesPlataforma,
    aviso: aviso,
    esc: esc,
    nombreUsuario: function () { var s = sesion(); return s ? s.nombre : ''; },
    estudianteFamilia: function () { var s = sesion(); return s && s.estudiante ? s.estudiante : null; },
    tokenAcceso: function () {
      // Token de la sesión Supabase (modo seguro). En modo local se usa la llave pública.
      try {
        var raw = localStorage.getItem('suite-escolar-auth');
        var t = raw ? JSON.parse(raw) : null;
        return (t && t.access_token) || CFG.SUPABASE_ANON_KEY;
      } catch (e) { return CFG.SUPABASE_ANON_KEY; }
    }
  };
})();

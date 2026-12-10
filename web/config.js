// =============================================================================
// CONFIGURACIÓN INSTITUCIONAL ÚNICA — Suite Escolar
// Todos los módulos leen este archivo. Cambie aquí, no dentro de cada módulo.
// =============================================================================
window.SUITE_CONFIG = {
  // --- Conexión a la base de datos (Supabase) --------------------------------
  // La "publishable key" es pública por diseño; la protección real de los datos
  // la dan las políticas RLS (ver supabase/02_seguridad_rls.sql).
  SUPABASE_URL: 'https://ftevfvpelrzbmytlhvbw.supabase.co',
  SUPABASE_ANON_KEY: 'sb_publishable_wHO3n4SsAiHgP18ejZcyVA_8ztZbiwi',

  // --- Institución -----------------------------------------------------------
  DEFAULT_COLEGIO_ID: 'tomas-carrasquilla-ied',
  NOMBRE_INSTITUCION: 'Colegio Tomás Carrasquilla I.E.D.',
  SIGLA_INSTITUCION: 'CTC',
  LEMA: 'Virtud, Ciencia, Libertad',
  CIUDAD: 'Bogotá D.C.',
  // Nombre de la plataforma (aparece en el inicio de sesión)
  PLATAFORMA: 'NexoAula',
  // Soporte por WhatsApp (solo lo ve el personal del colegio, no las familias).
  // Número con indicativo, solo dígitos. Si se deja vacío, el botón no aparece.
  SOPORTE_WHATSAPP: '573124947855',
  SOPORTE_MENSAJE: 'Hola, necesito ayuda con la plataforma NexoAula.',

  // --- Datos académicos compartidos por todos los módulos --------------------
  ANIO_LECTIVO: 2026,
  PERIODOS: ['PERIODO I', 'PERIODO II', 'PERIODO III', 'PERIODO IV'],
  PERIODO_ACTUAL: 'PERIODO IV',
  JORNADAS: ['Mañana', 'Tarde', 'Única'],
  // Escala SIEE (Decreto 1290)
  ESCALA_SIEE: { minima: 1.0, maxima: 5.0, basico: 3.0, alto: 4.0, superior: 4.6 },

  // --- Acceso ------------------------------------------------------------
  // 'auto' (recomendado): si la base de datos tiene instalado el sistema de
  //   cuentas (supabase/02_cuentas_y_seguridad.sql), cada persona entra con su
  //   documento y su contraseña. Si no, se usa la contraseña por perfil.
  // 'cuentas': siempre cuentas individuales (más rápido; use este cuando ya
  //   ejecutó 02_cuentas_y_seguridad.sql).
  // 'local': siempre contraseña por perfil (solo para pruebas).
  AUTH_MODE: 'cuentas',
  SESION_HORAS: 10,
  // Para cambiar una contraseña:  node scripts/generar-clave.mjs "NuevaClave"
  CREDENCIALES: {
    directivo:   { salt: '3d8caea5377213b95f4611e30017300b', hash: '7892edf72d408c9dd5cb162f53cfcb7787aaf2e5237939d4d9ee0e7b09ce07e4' },
    orientacion: { salt: '4a12bf9e1e1676bf0c3a56599335521b', hash: '464e29f855f7dd62532a7f1d7c084080a823324fe3e46d7872cdd35310a6232d' },
    docente:     { salt: '12d8ce7096445cfeb4a2f5c19d500155', hash: 'ebacbd5158a818f622faffbd4b8fa724f20ca890d039d2ffd432edc5c7c094c1' },
    acudiente:   { salt: 'a1520b2984e5684143415532b4daba19', hash: '9118b87231002e8fa74dc1a4829ac1bbe42f301ec3949e8cb887c3bb28951fbe' }
  }
};

// El colegio activo es siempre el configurado: ya no se escribe a mano en cada login.
window.getColegioId = function () {
  return window.SUITE_CONFIG.DEFAULT_COLEGIO_ID;
};

// Cliente Supabase único y compartido por la página. Cada petición lleva el
// token de la sesión (cabecera x-suite-token): la base de datos decide qué
// puede ver cada persona.
window.initSuiteSupabase = function () {
  let token = '';
  try {
    const s = JSON.parse(localStorage.getItem('suite_sesion_v1') || 'null');
    token = (s && s.token) || '';
  } catch (e) { /* sin sesión */ }
  if (window.__suiteSupabaseClient && window.__suiteSupabaseToken === token) return window.__suiteSupabaseClient;
  const { SUPABASE_URL, SUPABASE_ANON_KEY } = window.SUITE_CONFIG;
  if (window.supabase && SUPABASE_URL && SUPABASE_URL.startsWith('https://')) {
    window.__suiteSupabaseToken = token;
    window.__suiteSupabaseClient = window.supabase.createClient(SUPABASE_URL, SUPABASE_ANON_KEY, {
      auth: { persistSession: false, autoRefreshToken: false, detectSessionInUrl: false, storageKey: 'suite-escolar-auth' },
      global: { headers: token ? { 'x-suite-token': token } : {} }
    });
    return window.__suiteSupabaseClient;
  }
  return null;
};

// =============================================================================
// Generador de hash de contraseñas para web/config.js
// Uso:   node scripts/generar-clave.mjs "NuevaContraseña"
// Copie la línea resultante en SUITE_CONFIG.CREDENCIALES del perfil a cambiar.
// La contraseña en texto plano NUNCA se guarda en la carpeta web/.
// =============================================================================
import { webcrypto as crypto } from 'node:crypto';

const ITERACIONES = 150000;

async function hashClave(clave, salt) {
  const material = await crypto.subtle.importKey('raw', new TextEncoder().encode(clave), 'PBKDF2', false, ['deriveBits']);
  const bits = await crypto.subtle.deriveBits(
    { name: 'PBKDF2', hash: 'SHA-256', salt: new TextEncoder().encode(salt), iterations: ITERACIONES },
    material, 256
  );
  return Buffer.from(bits).toString('hex');
}

const clave = process.argv[2];
if (!clave) {
  console.error('Uso: node scripts/generar-clave.mjs "NuevaContraseña"');
  process.exit(1);
}
if (clave.length < 10) {
  console.error('La contraseña debe tener al menos 10 caracteres.');
  process.exit(1);
}
const salt = Buffer.from(crypto.getRandomValues(new Uint8Array(16))).toString('hex');
const hash = await hashClave(clave, salt);
console.log(`{ salt: '${salt}', hash: '${hash}' }`);

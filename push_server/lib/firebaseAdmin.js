// Initializes the Firebase Admin SDK once per serverless instance.
// The service-account key lives ONLY in the FIREBASE_SERVICE_ACCOUNT_B64
// environment variable on Vercel (base64 of the downloaded JSON file).
const admin = require('firebase-admin');

function getAdmin() {
  if (admin.apps.length === 0) {
    const b64 = process.env.FIREBASE_SERVICE_ACCOUNT_B64;
    if (!b64) {
      throw new Error('FIREBASE_SERVICE_ACCOUNT_B64 is not set');
    }
    const serviceAccount = JSON.parse(Buffer.from(b64, 'base64').toString('utf8'));
    admin.initializeApp({ credential: admin.credential.cert(serviceAccount) });
  }
  return admin;
}

module.exports = { getAdmin };

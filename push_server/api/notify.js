// POST /api/notify
// Headers: Authorization: Bearer <Firebase ID token of an owner/teacher>
// Body: { schoolId, type, studentIds[], title?, body? }
//
// Finds the parents linked to the students and sends a free FCM push.
// Never logs message text, tokens or passwords.
const { getAdmin } = require('../lib/firebaseAdmin');

const TYPES = ['fee_reminder', 'absent_alert', 'result_published', 'announcement'];
const MAX_STUDENTS = 500;
const MAX_TITLE = 60;
const MAX_BODY = 200;

// Bilingual (Urdu + English) defaults used when the app sends no text.
const DEFAULTS = {
  fee_reminder: {
    title: 'Fee reminder | فیس کی یاد دہانی',
    body: 'Your child\'s fee is pending. | آپ کے بچے کی فیس باقی ہے۔',
  },
  absent_alert: {
    title: 'Absent today | آج غیر حاضر',
    body: 'Your child was absent today. | آپ کا بچہ آج غیر حاضر تھا۔',
  },
  result_published: {
    title: 'Result published | نتیجہ جاری',
    body: 'A new result is available in the app. | ایپ میں نیا نتیجہ دستیاب ہے۔',
  },
  announcement: {
    title: 'Announcement | اعلان',
    body: 'You have a new announcement. | آپ کے لیے نیا اعلان ہے۔',
  },
};

function setCors(res) {
  // Needed when the app runs in a browser (Chrome) during testing.
  res.setHeader('Access-Control-Allow-Origin', '*');
  res.setHeader('Access-Control-Allow-Methods', 'POST, OPTIONS');
  res.setHeader('Access-Control-Allow-Headers', 'Content-Type, Authorization');
}

function chunk(list, size) {
  const out = [];
  for (let i = 0; i < list.length; i += size) out.push(list.slice(i, i + size));
  return out;
}

module.exports = async function handler(req, res) {
  setCors(res);
  if (req.method === 'OPTIONS') return res.status(204).end();
  if (req.method !== 'POST') return res.status(405).json({ error: 'method-not-allowed' });

  try {
    const admin = getAdmin();
    const db = admin.firestore();

    // ---- 1. Who is calling? ----
    const header = req.headers.authorization || '';
    const idToken = header.startsWith('Bearer ') ? header.slice(7) : null;
    if (!idToken) return res.status(401).json({ error: 'missing-token' });

    let decoded;
    try {
      decoded = await admin.auth().verifyIdToken(idToken);
    } catch (_) {
      return res.status(401).json({ error: 'invalid-token' });
    }

    const callerSnap = await db.collection('users').doc(decoded.uid).get();
    const caller = callerSnap.exists ? callerSnap.data() : null;

    // ---- 2. Validate the request ----
    const body = typeof req.body === 'string' ? JSON.parse(req.body || '{}') : (req.body || {});
    const schoolId = body.schoolId;
    const type = body.type;
    const studentIds = Array.isArray(body.studentIds) ? [...new Set(body.studentIds)] : [];

    if (
      !caller ||
      caller.isActive === false ||
      !['owner', 'teacher'].includes(caller.role) ||
      !schoolId ||
      caller.schoolId !== schoolId
    ) {
      return res.status(403).json({ error: 'forbidden' });
    }
    if (!TYPES.includes(type)) return res.status(400).json({ error: 'bad-type' });
    if (studentIds.length === 0 || studentIds.length > MAX_STUDENTS) {
      return res.status(400).json({ error: 'bad-student-count' });
    }
    if (studentIds.some((id) => typeof id !== 'string' || id.length === 0 || id.length > 128)) {
      return res.status(400).json({ error: 'bad-student-id' });
    }

    const title = (typeof body.title === 'string' && body.title.trim()
      ? body.title.trim() : DEFAULTS[type].title).slice(0, MAX_TITLE);
    const text = (typeof body.body === 'string' && body.body.trim()
      ? body.body.trim() : DEFAULTS[type].body).slice(0, MAX_BODY);

    // ---- 3. Find the parents (array-contains-any takes 30 ids at a time) ----
    const tokenOwners = new Map(); // token -> [user doc refs]
    for (const ids of chunk(studentIds, 30)) {
      const snap = await db
        .collection('users')
        .where('linkedStudentIds', 'array-contains-any', ids)
        .get();
      snap.forEach((doc) => {
        const u = doc.data();
        if (u.role !== 'parent' || u.schoolId !== schoolId) return;
        if (u.pushEnabled === false || u.isActive === false) return;
        const token = u.fcmToken;
        if (typeof token !== 'string' || token.length === 0) return;
        if (!tokenOwners.has(token)) tokenOwners.set(token, []);
        tokenOwners.get(token).push(doc.ref);
      });
    }
    const tokens = [...tokenOwners.keys()];

    // ---- 4. Send (multicast: 500 tokens per call) ----
    let successCount = 0;
    let failureCount = 0;
    const deadTokens = [];

    for (const batchTokens of chunk(tokens, 500)) {
      const result = await admin.messaging().sendEachForMulticast({
        tokens: batchTokens,
        notification: { title, body: text },
        data: { type: String(type), schoolId: String(schoolId) },
        android: { priority: 'high' },
      });
      successCount += result.successCount;
      failureCount += result.failureCount;
      result.responses.forEach((r, i) => {
        if (!r.success) {
          const code = r.error && r.error.code;
          if (
            code === 'messaging/registration-token-not-registered' ||
            code === 'messaging/invalid-registration-token'
          ) {
            deadTokens.push(batchTokens[i]);
          }
        }
      });
    }

    // Remove tokens FCM says are dead so they are not retried.
    for (const token of deadTokens) {
      for (const ref of tokenOwners.get(token) || []) {
        await ref.update({ fcmToken: admin.firestore.FieldValue.delete() }).catch(() => {});
      }
    }

    // ---- 5. One log document per send (counts only, never the text) ----
    await db.collection('schools').doc(schoolId).collection('notifications_log').add({
      type,
      channel: 'fcm',
      sentBy: decoded.uid,
      studentCount: studentIds.length,
      successCount,
      failureCount,
      createdAt: admin.firestore.FieldValue.serverTimestamp(),
    });

    return res.status(200).json({ ok: true, successCount, failureCount });
  } catch (err) {
    // No message text, tokens or secrets in the logs.
    console.error('notify failed:', err && err.code ? err.code : err && err.message);
    return res.status(500).json({ error: 'server-error' });
  }
};

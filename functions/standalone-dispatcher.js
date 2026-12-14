/**
 * ShanGo Standalone Background Ride Request Dispatcher Daemon
 *
 * This daemon runs continuously on Node.js and listens to Firestore in real-time.
 * It provides instant dispatching for local testing, staging, and dedicated server setups (Railway, Render, VPS).
 *
 * Usage:
 *   1. Local: Place `serviceAccountKey.json` in the `functions/` folder.
 *   2. Railway/Render: Set the `FIREBASE_SERVICE_ACCOUNT` environment variable to the JSON content of your serviceAccountKey.
 *   3. Run: `node functions/standalone-dispatcher.js`
 */

const admin = require('firebase-admin');
const path = require('path');
const fs = require('fs');
const http = require('http');

// 1. Initialize Firebase Admin SDK
const defaultKeyPath = path.join(__dirname, 'serviceAccountKey.json');
const filesInDir = fs.readdirSync(__dirname);
const autoFoundKey = filesInDir.find(f => f.endsWith('.json') && (f.includes('adminsdk') || f.includes('serviceAccount')));
const resolvedKeyPath = fs.existsSync(defaultKeyPath) ? defaultKeyPath : (autoFoundKey ? path.join(__dirname, autoFoundKey) : null);

if (process.env.FIREBASE_SERVICE_ACCOUNT) {
  try {
    let raw = process.env.FIREBASE_SERVICE_ACCOUNT.trim();
    if (!raw.startsWith('{')) {
      raw = Buffer.from(raw, 'base64').toString('utf8');
    }
    const serviceAccount = JSON.parse(raw);
    admin.initializeApp({
      credential: admin.credential.cert(serviceAccount),
      projectId: serviceAccount.project_id || 'shango-46a70',
    });
    console.log('Initialized Firebase Admin via FIREBASE_SERVICE_ACCOUNT environment variable.');
  } catch (err) {
    console.error('Failed to parse FIREBASE_SERVICE_ACCOUNT environment variable:', err);
    process.exit(1);
  }
} else if (resolvedKeyPath && fs.existsSync(resolvedKeyPath)) {
  const serviceAccount = require(resolvedKeyPath);
  admin.initializeApp({
    credential: admin.credential.cert(serviceAccount),
    projectId: serviceAccount.project_id || 'shango-46a70',
  });
  console.log(`Initialized Firebase Admin with local key: ${path.basename(resolvedKeyPath)}`);
} else {
  console.error('\n❌ [ERROR] Missing Firebase Admin Credentials!');
  console.error('Firebase Admin requires a private service account key to read Firestore and dispatch notifications.\n');
  console.error('👉 Quick 1-minute fix:');
  console.error('1. Open: https://console.firebase.google.com/project/shango-46a70/settings/serviceaccounts/adminsdk');
  console.error('2. Click "Generate new private key" -> "Generate key"');
  console.error('3. Rename the downloaded file to: serviceAccountKey.json');
  console.error('4. Put it in this folder:');
  console.error('   ' + path.join(__dirname, 'serviceAccountKey.json'));
  console.error('5. Re-run: node standalone-dispatcher.js\n');
  process.exit(1);
}

const db = admin.firestore();
const MAX_RADIUS_KM = 7.0;
const RIDE_TTL_SECONDS = 90;
const NOTIF_FRESHNESS_MS = 10 * 60 * 1000;

const VEHICLE_DISPLAY_NAMES = {
  Bike: 'Motorcycle',
  Auto: 'Rickshaw',
  'Para Rickshaw': 'Para Rickshaw (Chingchi)',
  Ambulance: 'Ambulance',
  Car: 'Car (City to City)',
  Truck: 'Truck',
  Bus: 'Bus',
  Wagon: 'Wagon',
};

function normalizeVehicleType(raw) {
  const v = String(raw || '').trim().toLowerCase();
  if (!v) return 'Bike';
  // Check Para Rickshaw / Chingchi BEFORE general Rickshaw
  if (v.includes('para') || v.includes('chingchi') || v.includes('chanchi') || v.includes('qingqi')) {
    return 'Para Rickshaw';
  }
  if (v.includes('ambulance') || v.includes('medical') || v.includes('emergency')) {
    return 'Ambulance';
  }
  if (v.includes('truck') || v.includes('cargo') || v.includes('loader') || v.includes('dumper')) {
    return 'Truck';
  }
  if (v.includes('bus') || v.includes('coach')) {
    return 'Bus';
  }
  if (v.includes('wagon') || v.includes('hiace') || v.includes('van') || v.includes('apv') || v.includes('grand cabin')) {
    return 'Wagon';
  }
  if (v.includes('auto') || v.includes('rickshaw') || v.includes('rekshwa') || v.includes('cng')) {
    return 'Auto';
  }
  if (v.includes('car') || v.includes('taxi') || v.includes('sedan') || v.includes('cab') || v.includes('city to city')) {
    return 'Car';
  }
  if (v.includes('bike') || v.includes('motor') || v.includes('scooter') || v.includes('moter') || v.includes('cycle')) {
    return 'Bike';
  }
  return 'Bike';
}

function vehiclesMatch(driverVehicle, requestedVehicle) {
  return normalizeVehicleType(driverVehicle) === normalizeVehicleType(requestedVehicle);
}

function displayNameForVehicle(raw) {
  const key = normalizeVehicleType(raw);
  return VEHICLE_DISPLAY_NAMES[key] || key;
}

async function cleanupInvalidTokens(resp, eligibleTokens, tokenToUidMap, { includeOnlineRiders = false } = {}) {
  if (!resp || resp.failureCount <= 0) return;
  const batch = db.batch();
  let invalidCount = 0;

  for (let idx = 0; idx < resp.responses.length; idx++) {
    const r = resp.responses[idx];
    if (r.success) continue;

    const errCode = r.error ? r.error.code : 'unknown';
    const badToken = eligibleTokens[idx];
    const uid = tokenToUidMap[badToken];

    if (
      uid &&
      (errCode === 'messaging/invalid-registration-token' ||
        errCode === 'messaging/registration-token-not-registered')
    ) {
      batch.set(
        db.collection('users').doc(uid),
        { fcmToken: admin.firestore.FieldValue.delete() },
        { merge: true }
      );
      if (includeOnlineRiders) {
        const onlineSnap = await db.collection('online_riders').doc(uid).get();
        if (onlineSnap.exists) {
          batch.update(onlineSnap.ref, { fcmToken: admin.firestore.FieldValue.delete() });
        }
      }
      invalidCount++;
    }
  }

  if (invalidCount > 0) {
    await batch.commit();
    console.log(`Cleaned up ${invalidCount} invalid FCM tokens.`);
  }
}

function calculateDistanceKm(lat1, lon1, lat2, lon2) {
  const R = 6371;
  const dLat = ((lat2 - lat1) * Math.PI) / 180;
  const dLon = ((lon2 - lon1) * Math.PI) / 180;
  const a =
    Math.sin(dLat / 2) * Math.sin(dLat / 2) +
    Math.cos((lat1 * Math.PI) / 180) *
      Math.cos((lat2 * Math.PI) / 180) *
      Math.sin(dLon / 2) *
      Math.sin(dLon / 2);
  const c = 2 * Math.atan2(Math.sqrt(a), Math.sqrt(1 - a));
  return R * c;
}

const processedRides = new Set();
const processedNotifications = new Set();

console.log('====================================================');
console.log('ShanGo Ride Request Background Dispatcher Started');
console.log('Listening for incoming rides & notifications in Firestore...');
console.log('====================================================');

// Real-time listener on unread Admin / Driver / Passenger notifications (push via FCM when offline/closed)
db.collection('notifications')
  .where('isRead', '==', false)
  .onSnapshot(async (snapshot) => {
    for (const change of snapshot.docChanges()) {
      if (change.type === 'added') {
        const notifId = change.doc.id;
        if (processedNotifications.has(notifId)) continue;
        processedNotifications.add(notifId);

        await dispatchNotificationDocument(notifId, change.doc.data());
      }
    }
  }, (err) => {
    console.error('Firestore notifications listener error:', err);
  });

// Real-time listener on active requested rides
db.collection('rides')
  .where('status', '==', 'requested')
  .onSnapshot(async (snapshot) => {
    for (const change of snapshot.docChanges()) {
      if (change.type === 'added') {
        const rideId = change.doc.id;
        if (processedRides.has(rideId)) continue;
        processedRides.add(rideId);

        const rideData = change.doc.data();
        await dispatchRideRequest(rideId, rideData);
      }
    }
  }, (err) => {
    console.error('Firestore rides listener error:', err);
  });

// Real-time listener for ride cancellations and acceptance to dismiss notifications
db.collection('rides')
  .onSnapshot((snapshot) => {
    for (const change of snapshot.docChanges()) {
      if (change.type === 'modified') {
        const rideId = change.doc.id;
        const data = change.doc.data();
        if (data.status === 'accepted') {
          notifyRidersRideUnavailable(rideId, data.riderId, 'accepted_by_other');
        } else if (data.status === 'cancelled') {
          notifyRidersRideUnavailable(rideId, null, 'passenger_cancelled');
        }
      }
    }
  }, (err) => {
    console.error('Firestore status listener error:', err);
  });

async function dispatchRideRequest(rideId, rideData) {
  const pickupLat = parseFloat(rideData.pickupLat);
  const pickupLng = parseFloat(rideData.pickupLng);

  if (isNaN(pickupLat) || isNaN(pickupLng)) {
    console.warn(`Ride ${rideId} missing valid pickup coordinates.`);
    return;
  }

  const reqVehicleKey = normalizeVehicleType(rideData.requestedVehicleType);
  const reqVehicleLabel = displayNameForVehicle(reqVehicleKey);
  console.log(`\n[NEW RIDE] Dispatching ${reqVehicleLabel} (${reqVehicleKey}) Ride ${rideId} at (${pickupLat}, ${pickupLng})`);

  try {
    const onlineSnap = await db.collection('online_riders')
      .where('isOnline', '==', true)
      .get();

    if (onlineSnap.empty) {
      console.log(`No online riders found for Ride ${rideId}.`);
      return;
    }

    const eligibleTokens = [];
    const eligibleRiderUids = [];
    const tokenToUidMap = {};

    for (const doc of onlineSnap.docs) {
      const data = doc.data();
      const uid = doc.id;

      if (data.isOnTrip === true) continue;

      if (data.vehicleType && !vehiclesMatch(data.vehicleType, reqVehicleKey)) {
        continue;
      }

      const rLat = parseFloat(data.lat);
      const rLng = parseFloat(data.lng);
      if (isNaN(rLat) || isNaN(rLng)) continue;

      const dist = calculateDistanceKm(pickupLat, pickupLng, rLat, rLng);
      if (dist > MAX_RADIUS_KM) continue;

      const userDoc = await db.collection('users').doc(uid).get();
      if (!userDoc.exists) continue;
      const uData = userDoc.data();
      if (uData.role !== 'rider' || uData.isSuspended === true || uData.isApproved === false) continue;

      const driverVehicle = data.vehicleType || uData.vehicleType || 'Bike';
      if (!vehiclesMatch(driverVehicle, reqVehicleKey)) {
        continue;
      }

      const token = data.fcmToken || uData.fcmToken;
      if (token && !eligibleTokens.includes(token)) {
        eligibleTokens.push(token);
        eligibleRiderUids.push(uid);
        tokenToUidMap[token] = uid;
      }
    }

    console.log(`Found ${eligibleTokens.length} eligible ${reqVehicleKey} online riders for Ride ${rideId}.`);
    if (eligibleTokens.length === 0) return;

    const estimatedFare = String(Math.round(rideData.estimatedFare || 300));
    const pickupAddress = String(rideData.pickupAddress || 'Nearby Pickup');
    const dropAddress = String(rideData.dropAddress || 'Destination');

    const payloadData = {
      type: 'NEW_RIDE_REQUEST',
      ride_request_id: String(rideId),
      vehicle_type: reqVehicleKey,
      vehicle_label: reqVehicleLabel,
      pickup_address: pickupAddress,
      drop_address: dropAddress,
      pickup_latitude: String(pickupLat),
      pickup_longitude: String(pickupLng),
      drop_latitude: String(rideData.dropLat || ''),
      drop_longitude: String(rideData.dropLng || ''),
      estimated_fare: estimatedFare,
      distance_km: String((rideData.distanceKm || 2.0).toFixed(1)),
      customer_name: String(rideData.customerName || 'Passenger'),
      customer_phone: String(rideData.customerPhone || ''),
      expires_at: String(Date.now() + (RIDE_TTL_SECONDS * 1000)),
    };

    const notifTitle = `NEW ${reqVehicleLabel.toUpperCase()} REQUEST! (PKR ${estimatedFare})`;
    const notifBody = `${reqVehicleLabel} • Pickup: ${pickupAddress} • PKR ${estimatedFare} (Cash) • Tap to accept`;

    const notificationPayload = {
      title: notifTitle,
      body: notifBody,
    };

    // Both notification + data payload:
    // When the app is closed/killed, Google Play Services system daemon ALWAYS displays the notification,
    // plays the custom sound 'ride_request', and vibrates on channel 'shango_ride_requests_v2'.
    // When the app is open, FirebaseMessaging.onMessage handles the custom UI and sound in foreground.
    const message = {
      tokens: eligibleTokens,
      notification: notificationPayload,
      android: {
        priority: 'high',
        ttl: RIDE_TTL_SECONDS * 1000,
        notification: {
          channelId: 'shango_ride_requests_v2',
          sound: 'ride_request',
          tag: `ride_${rideId}`,
          title: notifTitle,
          body: notifBody,
          icon: 'ic_launcher',
          color: '#F4C20D',
          clickAction: 'FLUTTER_NOTIFICATION_CLICK',
        },
        data: payloadData,
      },
      data: payloadData,
    };

    const resp = await admin.messaging().sendEachForMulticast(message);
    console.log(`Dispatched ${reqVehicleKey} request to ${resp.successCount} riders (${resp.failureCount} failed).`);

    await cleanupInvalidTokens(resp, eligibleTokens, tokenToUidMap, { includeOnlineRiders: true });
  } catch (err) {
    console.error(`Dispatch error for Ride ${rideId}:`, err);
  }
}

async function dispatchNotificationDocument(notifId, data) {
  if (!data || data.pushSent === true || data.isRead === true) return;

  try {
    // Guard against replaying old unread notifications on daemon restart
    if (data.createdAt && typeof data.createdAt.toDate === 'function') {
      const ageMs = Date.now() - data.createdAt.toDate().getTime();
      if (ageMs > NOTIF_FRESHNESS_MS) return;
    }

    const tokens = [];
    const tokenToUidMap = {};

    const addToken = (uid, token) => {
      if (token && typeof token === 'string' && token.length > 20 && !tokens.includes(token)) {
        tokens.push(token);
        tokenToUidMap[token] = uid;
      }
    };

    const isAdminTarget = data.recipientRole === 'admin' || data.recipientUid === 'admin';
    if (isAdminTarget) {
      const [isAdminSnap, roleAdminSnap] = await Promise.all([
        db.collection('users').where('isAdmin', '==', true).get(),
        db.collection('users').where('role', '==', 'admin').get(),
      ]);
      for (const doc of [...isAdminSnap.docs, ...roleAdminSnap.docs]) {
        const uData = doc.data() || {};
        if (uData.isSuspended === true) continue;
        addToken(doc.id, uData.fcmToken);
      }
    } else if (data.recipientUid) {
      const userSnap = await db.collection('users').doc(String(data.recipientUid)).get();
      if (userSnap.exists) {
        const uData = userSnap.data() || {};
        if (uData.isSuspended !== true) {
          addToken(userSnap.id, uData.fcmToken);
        }
      }
    }

    if (tokens.length === 0) {
      console.log(`[Notification ${notifId}] No FCM tokens found for target (role=${data.recipientRole}, uid=${data.recipientUid}).`);
      return;
    }

    const title = String(data.title || 'ShanGo Alert');
    const body = String(data.body || '');
    const payloadData = {
      type: String(data.type || 'general'),
      reference_id: String(data.referenceId || ''),
      referenceId: String(data.referenceId || ''),
      notification_id: String(notifId),
      recipient_role: String(data.recipientRole || ''),
      clickAction: 'FLUTTER_NOTIFICATION_CLICK',
    };

    const message = {
      tokens,
      notification: { title, body },
      android: {
        priority: 'high',
        notification: {
          channelId: 'shango_high_importance_channel',
          sound: 'default',
          tag: `notif_${data.type || 'general'}_${data.referenceId || notifId}`,
          title,
          body,
          icon: 'ic_launcher',
          color: '#F4C20D',
          clickAction: 'FLUTTER_NOTIFICATION_CLICK',
        },
        data: payloadData,
      },
      data: payloadData,
    };

    const resp = await admin.messaging().sendEachForMulticast(message);
    console.log(`[Notification ${notifId}] (${payloadData.type}) pushed to ${resp.successCount}/${tokens.length} devices.`);

    await db.collection('notifications').doc(notifId).set({
      pushSent: true,
      pushSentAt: admin.firestore.FieldValue.serverTimestamp(),
      pushTokenCount: tokens.length,
    }, { merge: true });

    await cleanupInvalidTokens(resp, tokens, tokenToUidMap, { includeOnlineRiders: false });
  } catch (err) {
    console.error(`[Notification ${notifId}] FCM dispatch error:`, err);
  }
}

async function notifyRidersRideUnavailable(rideId, acceptedRiderId, reason) {
  try {
    const onlineSnap = await db.collection('online_riders').where('isOnline', '==', true).get();
    const tokens = [];
    for (const doc of onlineSnap.docs) {
      if (acceptedRiderId && doc.id === acceptedRiderId) continue;
      const data = doc.data();
      if (data.fcmToken) tokens.push(data.fcmToken);
    }
    if (tokens.length === 0) return;

    const cancelMessage = {
      tokens: tokens,
      android: {
        priority: 'high',
        data: {
          type: 'RIDE_NO_LONGER_AVAILABLE',
          ride_request_id: rideId,
          reason: reason,
        },
      },
      data: {
        type: 'RIDE_NO_LONGER_AVAILABLE',
        ride_request_id: rideId,
        reason: reason,
      },
    };
    await admin.messaging().sendEachForMulticast(cancelMessage);
  } catch (e) {
    console.error('Error notifying ride unavailable:', e);
  }
}

// Minimal HTTP Health Check server for Railway/Render
const PORT = process.env.PORT || 8080;
const server = http.createServer((req, res) => {
  res.writeHead(200, { 'Content-Type': 'application/json' });
  res.end(JSON.stringify({ status: 'ok', service: 'shango-dispatcher', timestamp: new Date().toISOString() }));
});

server.on('error', (err) => {
  if (err.code === 'EADDRINUSE') {
    console.warn(`[Dispatcher] Port ${PORT} is already in use. HTTP health check server skipped, Firestore dispatcher continues running.`);
  } else {
    console.error('[Dispatcher] HTTP server error:', err);
  }
});

server.listen(PORT, () => {
  console.log(`Health check HTTP server listening on port ${PORT}`);
});

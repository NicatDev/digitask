/* eslint-disable no-undef */
// Register before Firebase so task clicks also work on its automatic notifications.
function getTaskId(data) {
    const id = String(data?.task_id ?? '');
    return data?.type === 'notification' && data.notification_type !== 'chat_message' &&
        /^[1-9][0-9]{0,18}$/.test(id) ? id : null;
}

self.addEventListener('notificationclick', (event) => {
    const data = event.notification.data;
    const taskId = getTaskId(data?.FCM_MSG?.data ?? data);
    if (!taskId) return;

    event.stopImmediatePropagation();
    event.notification.close();
    const url = new URL(`/tasks?task=${taskId}`, self.location.origin).href;
    event.waitUntil((async () => {
        const windows = await self.clients.matchAll({ type: 'window', includeUncontrolled: true });
        const existing = windows.find((client) => client.url === url);
        return existing ? existing.focus() : self.clients.openWindow(url);
    })());
});

// Arxa plan push — Firebase compat build (versiya npm firebase ilə uyğun saxlayın).
importScripts('https://www.gstatic.com/firebasejs/11.10.0/firebase-app-compat.js');
importScripts('https://www.gstatic.com/firebasejs/11.10.0/firebase-messaging-compat.js');

firebase.initializeApp({
    apiKey: 'AIzaSyBeYelvMbucRyROknuTx6_ov3ZLO2fP2hU',
    authDomain: 'digigroup-11ad6.firebaseapp.com',
    projectId: 'digigroup-11ad6',
    storageBucket: 'digigroup-11ad6.firebasestorage.app',
    messagingSenderId: '656216418148',
    appId: '1:656216418148:web:6c3c470ebc2292d0c6fc71',
    measurementId: 'G-210MWM4MR5',
});

const messaging = firebase.messaging();

messaging.onBackgroundMessage((payload) => {
    // Firebase already displays task pushes that carry a notification payload.
    if (payload.notification && getTaskId(payload.data)) return;
    const title = payload.notification?.title || 'Digitask';
    const options = {
        body: payload.notification?.body || '',
        data: payload.data || {},
    };
    return self.registration.showNotification(title, options);
});

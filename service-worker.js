self.addEventListener('push', function(event) {
  let data = {};
  try { data = event.data ? event.data.json() : {}; } catch (_) {}
  const title = data.title || 'Hotel Bandung Permai';
  const options = {
    body: data.body || 'Ada aktivitas baru di panel admin.',
    icon: './icon-192.png',
    badge: './icon-192.png',
    tag: data.tag || 'hbp-admin-update',
    renotify: true,
    data: { url: data.url || './admin.html' }
  };
  event.waitUntil(self.registration.showNotification(title, options));
});

self.addEventListener('notificationclick', function(event) {
  event.notification.close();
  const target = new URL((event.notification.data && event.notification.data.url) || './admin.html', self.location.origin).href;
  event.waitUntil(clients.matchAll({ type: 'window', includeUncontrolled: true }).then(function(list) {
    for (const client of list) {
      if (client.url.startsWith(self.location.origin) && 'focus' in client) {
        client.navigate(target);
        return client.focus();
      }
    }
    return clients.openWindow(target);
  }));
});

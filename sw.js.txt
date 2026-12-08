self.addEventListener('push', function(event){
  let data = {};
  try{ data = event.data ? event.data.json() : {}; }catch(e){ data = { body: event.data ? event.data.text() : '' }; }
  const title = data.title || 'Booking Baru - Hotel Bandung Permai';
  const options = { body: data.body || 'Ada booking baru masuk!', icon: '/favicon.ico', badge: '/favicon.ico', data: data.url || './admin.html', vibrate: [200,100,200] };
  event.waitUntil(self.registration.showNotification(title, options));
});
self.addEventListener('notificationclick', function(event){
  event.notification.close();
  event.waitUntil(clients.openWindow(event.notification.data || './admin.html'));
});

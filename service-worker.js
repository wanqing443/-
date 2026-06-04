/* ============================================================
 * 慢信Lite — Service Worker
 * ============================================================
 * 功能：
 *   1. 安装时缓存 index.html 和关键资源
 *   2. 请求优先从缓存返回（Cache-First 策略）
 *   3. 离线时使用缓存，在线时后台更新缓存
 * ============================================================ */

/* ---- 缓存名称（修改版本号可强制更新缓存） ---- */
var CACHE_NAME = 'slowletter-v1';

/* ---- 需要预缓存的文件列表 ---- */
var PRECACHE_URLS = [
  '/index.html'
];

/* ============================================================
 * install 事件：Service Worker 安装阶段
 * 预缓存指定的文件，确保离线时可用
 * ============================================================ */
self.addEventListener('install', function (event) {
  console.log('[SW] 正在安装...');

  // waitUntil() 确保缓存完成后再进入激活阶段
  event.waitUntil(
    caches.open(CACHE_NAME).then(function (cache) {
      console.log('[SW] 正在缓存文件：', PRECACHE_URLS);
      return cache.addAll(PRECACHE_URLS);
    }).then(function () {
      console.log('[SW] 安装完成，所有文件已缓存');
      // skipWaiting() 让新的 SW 立即生效，不等旧 SW 释放
      return self.skipWaiting();
    })
  );
});

/* ============================================================
 * activate 事件：Service Worker 激活阶段
 * 清理旧版本的缓存，避免存储空间浪费
 * ============================================================ */
self.addEventListener('activate', function (event) {
  console.log('[SW] 正在激活...');

  event.waitUntil(
    caches.keys().then(function (cacheNames) {
      return Promise.all(
        cacheNames.map(function (name) {
          // 删除不属于当前版本的缓存
          if (name !== CACHE_NAME) {
            console.log('[SW] 删除旧缓存：' + name);
            return caches.delete(name);
          }
        })
      );
    }).then(function () {
      console.log('[SW] 激活完成');
      // clientsClaim() 让 SW 立即控制所有页面
      return self.clients.claim();
    })
  );
});

/* ============================================================
 * fetch 事件：拦截所有网络请求
 * Cache-First 策略：
 *   1. 先从缓存中查找
 *   2. 缓存命中 → 直接返回
 *   3. 缓存未命中 → 发起网络请求
 *   4. 网络成功 → 缓存响应 → 返回
 *   5. 网络失败 → 返回离线提示页面（仅导航请求）
 * ============================================================ */
self.addEventListener('fetch', function (event) {
  event.respondWith(
    caches.match(event.request).then(function (cachedResponse) {
      // 缓存命中 → 直接返回缓存
      if (cachedResponse) {
        // 后台发起网络请求更新缓存（Stale-While-Revalidate）
        fetch(event.request).then(function (networkResponse) {
          if (networkResponse && networkResponse.status === 200) {
            caches.open(CACHE_NAME).then(function (cache) {
              cache.put(event.request, networkResponse.clone());
            });
          }
        }).catch(function () {
          // 网络更新失败，静默忽略
        });

        return cachedResponse;
      }

      // 缓存未命中 → 发起网络请求
      return fetch(event.request).then(function (networkResponse) {
        // 只缓存成功的 GET 请求
        if (networkResponse && networkResponse.status === 200 &&
            event.request.method === 'GET') {
          var responseToCache = networkResponse.clone();
          caches.open(CACHE_NAME).then(function (cache) {
            cache.put(event.request, responseToCache);
          });
        }
        return networkResponse;
      }).catch(function () {
        // 网络失败 + 缓存也未命中
        // 对于页面导航请求，返回简单的离线提示
        if (event.request.mode === 'navigate') {
          return new Response(
            '<!DOCTYPE html>' +
            '<html lang="zh-CN">' +
            '<head><meta charset="UTF-8">' +
            '<meta name="viewport" content="width=device-width,initial-scale=1.0">' +
            '<title>慢信Lite - 离线</title>' +
            '<style>' +
              'body{' +
                'display:flex;align-items:center;justify-content:center;' +
                'min-height:100vh;margin:0;font-family:sans-serif;' +
                'background:#121212;color:#fff;text-align:center' +
              '}' +
              'h1{font-size:48px;margin-bottom:8px}' +
              'p{color:rgba(255,255,255,0.5)}' +
            '</style>' +
            '</head>' +
            '<body>' +
            '<div>' +
              '<h1>📮</h1>' +
              '<p>当前离线，请检查网络连接</p>' +
            '</div>' +
            '</body>' +
            '</html>',
            { headers: { 'Content-Type': 'text/html; charset=utf-8' } }
          );
        }
        // 非导航请求（图片、脚本等）返回 408 错误
        return new Response('', { status: 408, statusText: 'Offline' });
      });
    })
  );
});

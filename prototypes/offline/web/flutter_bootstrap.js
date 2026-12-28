{{flutter_js}}
{{flutter_build_config}}

// The default bootstrap also registers flutter_service_worker.js. That worker
// unregisters itself and reloads its clients, which loops forever against sw.js.
_flutter.loader.load({ config: { canvasKitBaseUrl: 'canvaskit/' } });

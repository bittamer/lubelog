{{flutter_js}}
{{flutter_build_config}}

// Everything comes from this origin. ?renderer=canvaskit forces the dart2js and
// CanvasKit path that Safari and Firefox get. ?wasm=1 lets them try dart2wasm.
(() => {
  const params = new URLSearchParams(location.search);
  const config = {
    canvasKitBaseUrl: 'canvaskit/',
    fontFallbackBaseUrl: 'fallback-fonts/',
    suppressMultithreadingWarning: true,
  };
  if (params.has('renderer')) config.renderer = params.get('renderer');
  if (params.has('wasm')) config.wasmAllowList = { blink: true, gecko: true, webkit: true };
  _flutter.loader.load({ config }).catch(e => { console.error(e); proto.failed(); });
})();

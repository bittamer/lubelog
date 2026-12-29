{{flutter_js}}
{{flutter_build_config}}

// Everything comes from this origin. tools/build-web.sh renames canvaskit/ after the engine
// revision, so a release can never mix renderer versions. ?renderer=canvaskit selects the path
// that Safari and Firefox take.
(() => {
  const config = {
    canvasKitBaseUrl: 'canvaskit/',
    fontFallbackBaseUrl: 'fallback-fonts/',
    suppressMultithreadingWarning: true,
  };
  const renderer = new URLSearchParams(location.search).get('renderer');
  if (renderer) config.renderer = renderer;
  _flutter.loader.load({ config }).catch(error => {
    console.error(error);
    window.odx.failed();
  });
})();

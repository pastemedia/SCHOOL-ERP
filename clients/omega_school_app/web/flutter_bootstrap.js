{{flutter_js}}
{{flutter_build_config}}

// Schools may serve this client over a LAN without internet access.
_flutter.loader.load({
  config: { canvasKitBaseUrl: new URL('canvaskit/', document.baseURI).href }
});

{{flutter_js}}
{{flutter_build_config}}

// No Flutter service worker: sw.js (registered in index.html) handles
// offline start and the share target, and Flutter's worker would replace it.
_flutter.loader.load();

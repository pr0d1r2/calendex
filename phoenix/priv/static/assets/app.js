// Connects LiveView on pages that hold one (root §I ws, phoenix C3). The
// Phoenix and LiveView clients load before this file as globals, served
// from their packages by the endpoint, so no Node build exists.
(function () {
  "use strict";
  var csrfToken = document.querySelector("meta[name='csrf-token']").getAttribute("content");
  var liveSocket = new window.LiveView.LiveSocket("/live", window.Phoenix.Socket, {
    params: { _csrf_token: csrfToken }
  });
  liveSocket.connect();
  window.liveSocket = liveSocket;
})();

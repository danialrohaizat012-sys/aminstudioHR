// The phone's back button (Android) and swipe-back (iPhone) for the web app.
//
// Flutter does not add a browser history entry when a screen, dialog or
// sheet opens, so "back" left the app. On the web this observer adds one
// entry per opened route and turns the browser's back into closing the top
// route. Elsewhere it does nothing (native apps already handle back).

export 'back_button_stub.dart' if (dart.library.js_interop) 'back_button_web.dart';

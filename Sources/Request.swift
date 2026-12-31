import Foundation

// What the Calendar extension asks of the app, with the time it was asked. The reply to create is the link, or nothing if
// there is none.
enum Request: Int32 { case prepare, create }

var portName: CFString { "local.calzoom" as CFString }
let wakeURL = URL(string: "calzoom:")!

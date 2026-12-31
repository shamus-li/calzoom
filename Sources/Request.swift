import Foundation

// What the Calendar extension asks of the app. The reply to create is the link, or nothing if there is none.
enum Request: Int32 { case prepare, create }

var portName: CFString { "local.calzoom" as CFString }
let wakeURL = URL(string: "calzoom:")!

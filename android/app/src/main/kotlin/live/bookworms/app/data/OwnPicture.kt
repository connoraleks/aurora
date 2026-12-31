package live.bookworms.app.data

/** An image to be your picture. Its [name] says which kind it is ([live.bookworms.rules.ProfilePicture]), and is a new one each time. */
class OwnPicture(val name: String, val bytes: ByteArray, val type: String = "image/png")

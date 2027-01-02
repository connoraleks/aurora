package live.bookworms.app.push

/** Whether Google's alerts can come to this phone. */
enum class Reach {
    Yes,

    /** A phone without Google's services, or with ones that are switched off or too old. */
    NoGoogle,

    /** This copy of the app was made without push. */
    Nowhere,
}

/** Google's side: who carries an alert to this phone, and under which address. Nothing is asked of it before somebody wants alerts. */
interface PushLine {
    val reach: Reach

    /** Tells Google that this phone takes alerts, and gives back where to. Fails with an [java.io.IOException], whatever it was. */
    suspend fun address(): String

    /** Nothing comes here anymore. Whoever sends to the address hears that it's gone. Fails as [address] does. */
    suspend fun hangUp()
}

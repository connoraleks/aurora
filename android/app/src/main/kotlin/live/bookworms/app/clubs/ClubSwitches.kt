package live.bookworms.app.clubs

import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import live.bookworms.app.data.BackendError
import live.bookworms.app.data.ClubCareBackend
import live.bookworms.app.data.ClubSwitch
import live.bookworms.app.library.Old
import live.bookworms.app.library.Outcome
import live.bookworms.app.library.unlessOffline

/** What's switched on in a club. A switch moves at once, and back when it wasn't saved. Of quick taps the last one counts. */
internal class ClubSwitches(private val backend: ClubCareBackend, private val clubId: String) {
    private inner class One {
        /** As the club has it. Null while that isn't sure. */
        var had: Boolean? = null

        /** As it last said. */
        var told: Boolean? = null

        /** How often you moved it. */
        var times = 0
        var going = false
    }

    private val all = ClubSwitch.entries.associateWith { One() }
    private val shown = MutableStateFlow<Map<ClubSwitch, Boolean>>(emptyMap())

    /** Which are on. One isn't in it until that's known. */
    val on: StateFlow<Map<ClubSwitch, Boolean>> = shown.asStateFlow()

    private val couldnt = MutableStateFlow<Old?>(null)

    /** They couldn't be asked about. */
    val trouble: StateFlow<Old?> = couldnt.asStateFlow()

    suspend fun ask() {
        ask(null)
    }

    /** False when they can't be asked about. One that's being saved is left alone, for the answer can be from before that, but for the one it's [about]. */
    private suspend fun ask(about: ClubSwitch?): Boolean = try {
        val before = all.filter { (which, one) -> !one.going || which == about }.mapValues { it.value.times }
        val now = backend.clubSwitches(clubId)
        for (which in before.keys) all.getValue(which).told = which in now
        for ((which, one) in all) if (one.times == before[which]) {
            // You haven't moved it since.
            one.had = which in now
            if (!one.going) show(which, which in now)
        }
        couldnt.value = null
        true
    } catch (e: BackendError) {
        couldnt.value = if (e.isOffline) Old.Offline else Old.Failed
        false
    }

    private fun show(which: ClubSwitch, on: Boolean?) = shown.update { if (on == null) it - which else it + (which to on) }

    /** [refused] when you may not. */
    suspend fun set(which: ClubSwitch, on: Boolean, refused: suspend () -> Unit): Outcome {
        val one = all.getValue(which)
        show(which, on)
        one.times++
        if (one.going) return Outcome.Busy
        one.going = true
        try {
            while (shown.value[which] != one.had) {
                val to = shown.value.getValue(which)
                try {
                    backend.setClubSwitch(clubId, which, to)
                    one.had = to
                    one.told = to
                } catch (e: BackendError) {
                    val before = one.times
                    if (e.isUnsure && ask(which)) {
                        // Moved again meanwhile: that's sent whatever became of this one.
                        if (one.times != before) one.had = null
                        if (one.had == null || one.had == to) continue
                    }
                    show(which, one.had ?: one.told)
                    val notYours = e.code == ClubCareBackend.NOT_YOURS
                    if (notYours) refused()
                    return Outcome.Failed((if (notYours) which.refusal else "Couldn't save. Try again.").unlessOffline(e))
                }
            }
            return Outcome.Saved
        } finally {
            one.going = false
        }
    }

    private val ClubSwitch.refusal: String get() = when (this) {
        ClubSwitch.Chat -> "Only the owner and admins can switch the chat on or off."
        ClubSwitch.Sharing -> "Couldn't save. Only the owner and admins can change this."
        ClubSwitch.Superlatives -> "Only the owner and admins can switch superlatives on or off."
    }
}

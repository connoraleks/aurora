package live.bookworms.app

import live.bookworms.app.push.PretendGoogle
import live.bookworms.app.push.PushLine

/** The app as it's built on a computer. */
class DebugBookWorms : BookWorms() {
    override fun pushLine(): PushLine = PretendGoogle(this, super.pushLine())
}

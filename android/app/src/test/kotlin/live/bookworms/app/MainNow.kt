package live.bookworms.app

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.job
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.test.TestCoroutineScheduler
import kotlinx.coroutines.test.UnconfinedTestDispatcher
import kotlinx.coroutines.test.resetMain
import kotlinx.coroutines.test.setMain
import org.junit.rules.ExternalResource

/**
 * The main thread is the test's own, and does things at once. What the models a test [kept] still
 * do, such as writing to the phone, ends before the next test starts.
 */
@OptIn(ExperimentalCoroutinesApi::class)
class MainNow : ExternalResource() {
    private val models = mutableListOf<ViewModel>()
    private val clock = TestCoroutineScheduler()

    fun <T : ViewModel> kept(model: T): T = model.also { models += it }

    override fun before() = Dispatchers.setMain(UnconfinedTestDispatcher(clock))

    /** Beside the test, until it waits for something. */
    fun launch(work: suspend () -> Unit) {
        CoroutineScope(Dispatchers.Main).launch { work() }
    }

    /** Lets so many milliseconds go by for whoever waits on the main thread. */
    fun after(ms: Long) {
        clock.advanceTimeBy(ms)
        clock.runCurrent()
    }

    override fun after() {
        runBlocking { for (model in models) model.viewModelScope.coroutineContext.job.cancelAndJoin() }
        Dispatchers.resetMain()
    }
}

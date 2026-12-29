package live.bookworms.app

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.job
import kotlinx.coroutines.runBlocking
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

    fun <T : ViewModel> kept(model: T): T = model.also { models += it }

    override fun before() = Dispatchers.setMain(UnconfinedTestDispatcher())

    override fun after() {
        runBlocking { for (model in models) model.viewModelScope.coroutineContext.job.cancelAndJoin() }
        Dispatchers.resetMain()
    }
}

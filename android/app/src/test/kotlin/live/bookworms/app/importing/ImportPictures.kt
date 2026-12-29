package live.bookworms.app.importing

import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.remember
import androidx.compose.ui.test.ComposeUiTest
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.waitUntilExactlyOneExists
import androidx.compose.ui.unit.dp
import java.io.File
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.flow.map
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import live.bookworms.app.data.FakeBackend
import live.bookworms.app.data.ImportCheck
import live.bookworms.app.data.ImportCount
import live.bookworms.app.data.ImportRecord
import live.bookworms.app.data.ImportSource
import live.bookworms.app.data.Imports
import live.bookworms.app.data.ME
import live.bookworms.app.data.ReadExport
import live.bookworms.app.data.SavedCopies
import live.bookworms.app.design.picture
import live.bookworms.app.library.Notes
import live.bookworms.app.library.ShelfModel
import live.bookworms.app.shell.LocalPageRoom
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment

@OptIn(ExperimentalTestApi::class)
@RunWith(RobolectricTestRunner::class)
class ImportPictures {
    private val service = FakeBackend().apply {
        imports = Imports(
            listOf(ImportRecord("i2", "goodreads", added = 312, merged = 4, createdAt = "2026-12-20T18:00:00+00:00"), ImportRecord("i1", "hardcover", added = 9, createdAt = "2026-11-02T18:00:00+00:00", undoneAt = "2026-11-03T18:00:00+00:00")),
        )
        export = ReadExport(ImportSource.Goodreads, ReadExport.Summary(1_204, 988, 3, 201, 12, 140, 6), 2, (1..60).map { JsonObject(mapOf("status" to JsonPrimitive("finished"))) })
    }

    private fun draw(name: String, until: String, then: ComposeUiTest.() -> Unit = {}, start: (ImportModel) -> Unit = {}) = picture(name, until = hasText(until), then = then) {
        val before = remember { service.imports.copy(imports = service.imports.imports.filter { it.id != "import-1" }) }
        val model = remember {
            service.imports = before
            ImportModel(service, ShelfModel(service, SavedCopies(File(RuntimeEnvironment.getApplication().cacheDir, "copies")), ME), Notes()).also(start)
        }
        CompositionLocalProvider(LocalPageRoom provides PaddingValues(horizontal = 20.dp)) { ImportPage(model) {} }
    }

    @Test fun `how to get the file`() = draw("import", "Goodreads · Dec 20, 2026")

    @Test fun `what's in it`() = draw("import-ready", "1,204 books in your Goodreads export") { it.read("goodreads_library_export.csv") { ByteArray(9) } }

    @Test fun `on its way, with matches to check`() {
        service.imports = service.imports.copy(checks = listOf(ImportCheck("c1", ImportCheck.Original("The Lantern-Keeper: A Novel"), ImportCheck.Book("b1", "The Lantern Keeper", listOf("Mara Ellison"), publishedYear = 2019))))
        service.counted = { ImportCount(added = 18, merged = 2) }
        var times = 0
        service.before = { if (it.startsWith("importRows") && ++times % 2 == 0) awaitCancellation() }
        draw("import-running", "1,204 books in your Goodreads export", then = {
            onNode(hasText("Import 60 books")).performScrollTo().performClick()
            waitUntilExactlyOneExists(hasText("Importing 20 of 60…"), 5_000)
        }) { it.read("goodreads_library_export.csv") { ByteArray(9) } }
    }
}

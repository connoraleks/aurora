package live.bookworms.app.clubs

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import live.bookworms.app.data.Club
import live.bookworms.app.data.ClubMember
import live.bookworms.app.design.Beside
import live.bookworms.app.design.CardAction
import live.bookworms.app.design.Chevron
import live.bookworms.app.design.GlassPanel
import live.bookworms.app.design.Hint
import live.bookworms.app.design.Lines
import live.bookworms.app.design.SmallPill
import live.bookworms.app.design.Theme
import live.bookworms.app.design.reaching
import live.bookworms.app.design.seen
import live.bookworms.app.friends.PersonRow
import live.bookworms.rules.ClubPlace
import live.bookworms.rules.ClubRoom
import live.bookworms.rules.Person
import live.bookworms.rules.Superlatives
import live.bookworms.rules.Words

/** What the club says of itself, and the first of its members, each with where they are in the club's book or what they've read and the title they hold, and the way to all of them (ClubMembersCard on the iPhone). */
@Composable
internal fun MembersCard(club: Club, places: List<ClubPlace>?, room: ClubRoom?, titles: Superlatives?, doors: ClubDoors) = GlassPanel(Modifier.fillMaxWidth()) {
    val all = { doors.people(club.id) }
    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
        val name = @Composable { Row(
            Modifier.reaching().clip(RoundedCornerShape(12.dp)).clickable(onClickLabel = "See all members", role = Role.Button, onClick = all).heightIn(min = 48.dp).semantics { heading() },
            horizontalArrangement = Arrangement.spacedBy(4.dp), verticalAlignment = Alignment.CenterVertically,
        ) {
            Text(Words.counted(club.members.size, "member"), Modifier.seen(), style = Theme.display(20))
            Chevron()
        } }
        if (!club.role.isAdmin) name() else Beside(Modifier.fillMaxWidth()) {
            name()
            SmallPill("Invite", { doors.invite(club.id) })
        }
        club.description?.let { Hint(it, Modifier.padding(bottom = 6.dp)) }
        Lines(club.members.take(ClubRoom.MEMBER_ROWS), { it.userId }) { member ->
            val line = ClubRoom.memberLine(club.current?.book?.title, places?.find { it.userId == member.userId }, room?.members?.get(member.userId), member.joinedAt)
            MemberRow(member, line, ClubRoom.memberBadge(member.userId, member.role, room?.founder, titles), doors.person)
        }
        if (club.members.size > ClubRoom.MEMBER_ROWS) CardAction("All ${Words.formatCount(club.members.size)} members", onClick = all)
    }
}

/** Somebody of a club, with a [line] on them and what they are in it. Who isn't there anymore has no page. */
@Composable
internal fun MemberRow(member: ClubMember, line: String, tag: String?, open: (username: String) -> Unit, strong: Boolean = false) = PersonRow(
    member.person ?: Person(member.userId, "", member.name), member.person?.let { { open(it.username) } }, line, tag?.let { { ClubTag(it, strong) } },
)

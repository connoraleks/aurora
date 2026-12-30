import type { Suggestion } from "@/domain/discovery";

/** Which suggested book a form is about. */
export function BookFields({ item }: { item: Suggestion }) {
  return (
    <>
      {item.bookId && <input type="hidden" name="bookId" value={item.bookId} />}
      {item.clubId && <input type="hidden" name="clubId" value={item.clubId} />}
      <input type="hidden" name="candidate" value={JSON.stringify(item.candidate)} />
    </>
  );
}

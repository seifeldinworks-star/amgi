-- Study progress of the collection attached as "other", for the cards that the
-- open collection has too. The app's engine and the add-on both run this file.
--
-- Every review counts. The schedule comes from the side that studied the card
-- last, or else changed it last. A card stays suspended if that is the newest
-- thing that happened to it. Cards in a filtered deck only get the reviews.
--
-- Cards match by note guid and position, because an import may give the same
-- card another id. "cross" keeps SQLite from pairing every card with every other
-- one, which takes minutes in a large collection.
create temp table shared_cards as
select c.id as id, o.id as other_id, o.mod > c.mod as newer,
    c.odid = 0 and o.odid = 0 as plain, c.queue as our_queue, o.queue as their_queue,
    ifnull((select max(id) from main.revlog where cid = c.id), 0) as our_last,
    ifnull((select max(id) from other.revlog where cid = o.id), 0) as their_last,
    (c.type, c.queue, c.ivl, c.factor, c.reps, c.lapses, c.left, c.flags)
        is not (o.type, o.queue, o.ivl, o.factor, o.reps, o.lapses, o.left, o.flags) as differs,
    exists (select 1 from other.revlog r where r.cid = o.id
        and not exists (select 1 from main.revlog where id = r.id)) as has_reviews
from other.cards o
cross join other.notes n on n.id = o.nid
cross join main.notes m on m.guid = n.guid
cross join main.cards c on c.nid = m.id and c.ord = o.ord
group by c.id;

-- Only the cards that change.
create temp table progress as
select *, case when iif(newer, their_queue, our_queue) = -1 then -1
    when takes then their_queue else our_queue end as queue
from (select *, plain and (their_last > our_last or their_last = our_last and newer and differs) as takes
    from shared_cards);

drop table shared_cards;

delete from progress where not (has_reviews or takes or plain and queue != our_queue);

-- @today

-- What the reviews since "?" (in ms) add to today's counts of each deck, which
-- its daily limits go by. A new card had no interval before its first answer.
select iif(c.odid, c.odid, c.did), sum(r.type = 0 and r.lastIvl = 0), sum(r.type = 1), sum(r.time)
from progress p
join other.revlog r on r.cid = p.other_id
join main.cards c on c.id = p.id
where r.id >= ? and r.type < 3 and not exists (select 1 from main.revlog where id = r.id)
group by 1;

-- @take

-- Studied cards are due on a day counted from the creation of their own
-- collection. A learning step within the day is due at a timestamp.
update main.cards set type = o.type, ivl = o.ivl, factor = o.factor, reps = o.reps,
    lapses = o.lapses, left = o.left, data = o.data,
    due = case when o.type = 0 or o.due >= 1000000000 then o.due
        else o.due - cast(round(
            ((select crt from main.col) - (select crt from other.col)) / 86400.0) as integer) end
from other.cards o join progress p on p.other_id = o.id
where main.cards.id = p.id and p.takes;

update main.cards set queue = p.queue, flags = iif(p.newer, o.flags, main.cards.flags),
    mod = max(o.mod, main.cards.mod), usn = -1
from other.cards o join progress p on p.other_id = o.id
where main.cards.id = p.id and p.plain and (p.takes or p.queue != p.our_queue);

insert or ignore into main.revlog (id, cid, usn, ease, ivl, lastIvl, factor, time, type)
select r.id, p.id, -1, r.ease, r.ivl, r.lastIvl, r.factor, r.time, r.type
from other.revlog r join progress p on p.other_id = r.cid;

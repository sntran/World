---- MODULE LogStore ----
(***************************************************************************)
(* The log of the node and its store (World.Log.Server, World.Log.Store). *)
(* The log gives each new event the next id, and sends it to the         *)
(* watchers at once. It keeps the event in a buffer, and puts the buffer  *)
(* into the store when it has Batch events, or after a time. The VM can   *)
(* stop (a deploy, too little memory): the buffer is lost. A new log      *)
(* starts from the last id of the store, plus Gap, and puts that id into  *)
(* the store at once (Mark). A client that knows an id (Last-Event-ID)    *)
(* must never get another event with that id.                             *)
(*                                                                         *)
(* A new VM can also come from the memory image of the first VM (the edge  *)
(* makes the image at the first start): no new log starts, and the log has *)
(* the last id of the image. The store knows the log that opened it, and   *)
(* a new object of the VM knows none. With Check, a log makes an event     *)
(* only when it has the store open, and opens it again when it has not.    *)
(***************************************************************************)
EXTENDS Naturals, FiniteSets, Sequences

CONSTANTS
    N,          \* the events that the node makes
    Batch,      \* the log puts its buffer into the store at this count
    Crashes,    \* the most times that the VM stops
    Gap,        \* the ids that a new log leaves after the last id of the store
    Mark,       \* TRUE: a new log puts its first id into the store at once
    Images,     \* TRUE: a new VM comes from the memory image of the first VM
    Check       \* TRUE: the log makes an event only when it has the store open

VARIABLES
    up,         \* the log runs
    last,       \* the id of the last event of the log
    buffer,     \* the ids of the buffer, in order
    stored,     \* the ids in the store
    named,      \* each pair <<id, event>> that the log sent: the watchers know it
    made,       \* the events that the node made
    crashed,    \* the times that the VM stopped
    open        \* the log that runs is the one that opened the store

vars == <<up, last, buffer, stored, named, made, crashed, open>>

Max(S) == IF S = {} THEN 0 ELSE CHOOSE x \in S : \A y \in S : y <= x

Init ==
    /\ up = TRUE
    /\ last = 0
    /\ buffer = <<>>
    /\ stored = {}
    /\ named = {}
    /\ made = 0
    /\ crashed = 0
    /\ open = TRUE

\* The node makes an event: it gets the next id, goes to the watchers, and
\* into the buffer; a full buffer goes into the store.
Publish ==
    /\ up /\ made < N
    /\ Check => open
    /\ made' = made + 1
    /\ last' = last + 1
    /\ named' = named \cup {<<last + 1, made + 1>>}
    /\ IF Len(buffer) + 1 >= Batch
       THEN /\ stored' = stored \cup {buffer[i] : i \in 1..Len(buffer)} \cup {last + 1}
            /\ buffer' = <<>>
       ELSE /\ buffer' = Append(buffer, last + 1)
            /\ UNCHANGED stored
    /\ UNCHANGED <<up, crashed, open>>

\* The time of a batch: the buffer goes into the store.
Flush ==
    /\ up /\ buffer /= <<>>
    /\ stored' = stored \cup {buffer[i] : i \in 1..Len(buffer)}
    /\ buffer' = <<>>
    /\ UNCHANGED <<up, last, named, made, crashed, open>>

\* The VM stops: the memory and the buffer are lost.
Crash ==
    /\ up /\ crashed < Crashes
    /\ up' = FALSE
    /\ buffer' = <<>>
    /\ crashed' = crashed + 1
    /\ UNCHANGED <<last, stored, named, made, open>>

\* The log opens the store: it goes on from the last id of the store, plus
\* Gap. With Mark, it puts its first id into the store before any other
\* event (the event "started"), so the next new log starts after it.
Opened ==
    /\ last' = Max(stored) + Gap
    /\ stored' = IF Mark THEN stored \cup {Max(stored) + Gap} ELSE stored
    /\ open' = TRUE

\* A new VM starts a new log.
Restart ==
    /\ ~Images /\ ~up
    /\ up' = TRUE
    /\ Opened
    /\ UNCHANGED <<buffer, named, made, crashed>>

\* A new VM comes from the memory image: the log has the last id of the
\* first start (0), and it does not have the store open.
Image ==
    /\ Images /\ ~up
    /\ up' = TRUE
    /\ last' = 0
    /\ open' = FALSE
    /\ UNCHANGED <<buffer, stored, named, made, crashed>>

\* A log that does not have the store open opens it again, before an event.
Again ==
    /\ Check /\ up /\ ~open
    /\ Opened
    /\ UNCHANGED <<up, buffer, named, made, crashed>>

\* Each event is made and in the store: no deadlock at the end.
Over == made = N /\ up /\ buffer = <<>> /\ UNCHANGED vars

Next == Publish \/ Flush \/ Crash \/ Restart \/ Image \/ Again \/ Over

Spec == Init /\ [][Next]_vars /\ WF_vars(Next)

\* --- Invariants --------------------------------------------------------

\* An id names one event only.
OneName == \A p, q \in named : p[1] = q[1] => p[2] = q[2]

\* The buffer is never full: it goes into the store at Batch events, so a
\* stop of the VM loses fewer than Batch ids.
SmallBuffer == Len(buffer) < Batch

\* The ids of the log go up: each new id is over each id of the store.
UpOnly == open => \A id \in stored : id <= last
====

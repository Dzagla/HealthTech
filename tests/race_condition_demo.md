<!--
  WHAT GOES HERE (LO2, the most lab-dependent objective): a reproducible two-window demo of the race condition between two
  concurrent refreshes, then the same interleaving with your resolution applied. Feeds ADR-005.
  Use a small throwaway table or a copy of your fact window, not the live fact table you measure with.
-->

# Race condition demo

## Setup (isolation level = READ COMMITTED, default)
## Interleaving script (window A / window B, step by step)
| Step | Window A | Window B | Observed |
|---|---|---|---|
| 1 | BEGIN; | BEGIN; | |
| 2 | DELETE window | DELETE window | |
| 3 | INSERT window | INSERT window | |
| 4 | COMMIT | | |
| 5 | | COMMIT | result: duplicate / empty / correct? |

## Wrong outcome observed (counts)
## Resolution applied: advisory lock | Serializable + retry (SQLSTATE 40001) | unique key + ON CONFLICT
## Same interleaving, after the fix (counts)
## What the fix does NOT protect against

---
title: Build dot with the installed Habu
status: active
priority: 2
issue-type: task
created-at: "2026-12-22T12:01:58.081109+01:00"
---

Problem: dots master 9a97c6e does not build with Habu 3006a385, the shared install: sh build.sh stops at 'inferred: n --, help: give c! u8 ^u8', so a new machine cannot get dot from source. Acceptance: sh build.sh makes bin/dot with the installed hb on neubau and weltbau, and the tests in tests/ pass. Depends: none. Claim: agent=norbert workspace=.jj-ws.noindex/hbport.

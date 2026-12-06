# ADR 0001: Pi, not the leaderboard

Pi stays the harness. The December 2026 leaderboard does not show it tied for first, and the number it does show was measured on Pi 1.2.0 with open models. We pin 1.8.0 and quote the board with a date when we mention it. The reason to keep Pi is the extension API (`tool_call` can block, `agent_before_settle` can continue) and the size of the core.

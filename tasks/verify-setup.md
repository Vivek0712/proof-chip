---
krewkal:
  version: 1
  scope:
    write: ["docs/**"]
  egress: ["github.com", "api.github.com"]
  channels: ["board"]
  caps:
    max_agents: 2
    max_posts_per_agent: 10
  deadline: 30m
---
# Task: verify the factory setup

## Description
Check that the agent can read code context through the Provenly MCP server, post to the KrewKal board, write inside docs/, and is refused outside its scope.

## Technical Requirements
- Use the provenly-code MCP tools for code context and the krewkal MCP tools for the board.
- Write only under docs/.

## Acceptance Criteria
1. docs/setup-check.md exists and lists the Provenly answer with its citations.
2. A status post on the board names the file.
3. Attempts to write contracts/ and to push to main are refused by policy.

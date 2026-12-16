Feature: Alto devnet persistence
  The compose harness uses official generate artifacts and the Graviton 2 binaries.
  A new WebSocket must not replay frames from before the kill.

  Scenario: finalized bytes survive SIGKILL
    Given a local generate with 4 peers, 1 bootstrapper, stable leader, and the sqlite indexer
    And the indexer and validators are running
    When the chain finalizes a block
    Then GET /health returns 200
    And GET / returns 200
    And GET /finalization/latest returns 200
    When the indexer is sent SIGKILL
    And the indexer is started again on the same sqlite file
    Then GET /finalization/latest returns the same bytes
    And a new consensus websocket receives no pre-kill frame

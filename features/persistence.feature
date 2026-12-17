Feature: Indexer SQLite persistence

  Scenario: finalized bytes survive SIGKILL
    Given a local deploy generate with 4 peers, 1 bootstrapper, stable leader and sqlite indexer with database outside the repo
    And four validator containers and one indexer container running on a private network not the host network
    And only the indexer port 8080 is published
    When the network is up
    Then GET /health returns 200
    And GET / returns 200
    And the bytes of GET /finalization/latest are captured
    When the indexer container is SIGKILLed and restarted against the same sqlite file
    Then the bytes of GET /finalization/latest are unchanged
    And a new websocket receives no pre-kill frame

  Scenario: SQLite uses WAL and stores encoded bodies
    Given the indexer is started with --database
    Then it opens the database with WAL and synchronous=FULL
    And it stores encoded bodies
    And WebSocket does not replay pre-restart frames

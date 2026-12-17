Feature: LocalStack multi-region topology

  Scenario: localstack apply creates four VPCs and six peerings
    Given LocalStack is available
    When infra/envs/dev is applied to LocalStack with temporary state
    Then four VPCs are created
    And six peering connections are created
    And destroy leaves no state behind

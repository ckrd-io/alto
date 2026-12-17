Feature: Script contracts

  Scenario: generate refuses an output path inside the repo
    Given the repository root
    When scripts/devnet-generate.sh is invoked with an output path inside the repo
    Then the command exits with a non-zero status
    And the error message contains "refusing to write keys inside the repo"

  Scenario: phase3-check never applies terraform
    Given the file scripts/phase3-check.sh
    When its contents are examined
    Then the string "terraform apply" does not appear in the file

  Scenario: graviton2 targets neoverse-n1
    Given the file scripts/graviton2.sh
    When its contents are examined
    Then it sets CARGO_TARGET_AARCH64_UNKNOWN_LINUX_GNU_RUSTFLAGS to include neoverse-n1
    And it does not contain neoverse-512tvb

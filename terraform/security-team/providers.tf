provider "aws" {
  region = var.aws_region

  # Hard fail-fast if the credentials resolved by the default chain are not
  # in the account the security team is supposed to be operating on. The
  # data-source precondition below is defense-in-depth and produces a
  # friendlier error message, but allowed_account_ids is what guarantees
  # the plan never queries AWS at all when the account is wrong.
  allowed_account_ids = [var.aws_account_id]
}

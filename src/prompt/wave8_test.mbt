///|
test "prompt: immutable versions, atomic alias promotion, rollback, and diff" {
  let reg = @prompt.PromptRegistry::new()
  let v1 = reg.commit("qa", "Answer: {{q}}", variables=["q"], metadata={
    "owner": "team-a",
  })
  let v2 = reg.commit(
    "qa",
    "Step by step: {{q}} ({{lang}})",
    variables=["q", "lang"],
    metadata={ "owner": "team-b" },
  )
  assert_eq(v1.version, 1)
  assert_eq(v2.version, 2)
  assert_eq(reg.count("qa"), 2)
  assert_true(reg.promote("qa", 1, "prod"))
  assert_eq(reg.get_label("qa", "prod").map(v => v.version), Some(1))
  assert_true(reg.promote("qa", 2, "prod"))
  assert_eq(reg.get_label("qa", "prod").map(v => v.version), Some(2))
  assert_false(reg.promote("qa", 9, "prod"))
  assert_true(reg.promote("qa", 1, "prod"))
  assert_eq(reg.get_label("qa", "prod").map(v => v.version), Some(1))
  let d = @prompt.diff_prompts(v1, v2)
  assert_true(d.template_changed)
  assert_eq(d.added_vars, ["lang"])
  assert_eq(d.changed_meta, ["owner"])
}

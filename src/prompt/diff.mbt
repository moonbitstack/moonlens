// Structured diff between two prompt versions or tune slot snapshots.

///|
/// Field-level difference report comparing `before` against `after`.
#derive(Eq, @debug.Debug)
pub(all) struct PromptDiff {
  name : String
  from_version : Int32
  to_version : Int32
  template_changed : Bool
  added_vars : Array[String]
  removed_vars : Array[String]
  changed_meta : Array[String]
}

///|
/// Compute a structured diff between two [`PromptVersion`] records.
pub fn diff_prompts(
  before : PromptVersion,
  after : PromptVersion,
) -> PromptDiff {
  let added : Array[String] = []
  let removed : Array[String] = []
  for v in after.variables {
    if !before.variables.contains(v) {
      added.push(v)
    }
  }
  for v in before.variables {
    if !after.variables.contains(v) {
      removed.push(v)
    }
  }
  let changed_meta : Array[String] = []
  for kv in after.metadata {
    if before.metadata.get(kv.0) != Some(kv.1) {
      changed_meta.push(kv.0)
    }
  }
  for kv in before.metadata {
    if !after.metadata.contains(kv.0) && !changed_meta.contains(kv.0) {
      changed_meta.push(kv.0)
    }
  }
  {
    name: after.name,
    from_version: before.version,
    to_version: after.version,
    template_changed: before.template != after.template,
    added_vars: added,
    removed_vars: removed,
    changed_meta,
  }
}

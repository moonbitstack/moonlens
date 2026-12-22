// Immutable prompt and CompiledProfile version registry with atomic environment aliases.

///|
/// Immutable versioned prompt template record.
#derive(Eq, @debug.Debug, @json.ToJson, @json.FromJson)
pub(all) struct PromptVersion {
  name : String
  version : Int32
  template : String
  variables : Array[String]
  metadata : Map[String, String]
}

///|
/// In-memory prompt registry supporting immutable commits, atomic alias
/// promotion (`prod`/`staging`/`canary`), and zero-downtime rollback.
pub struct PromptRegistry {
  versions : Map[String, Array[PromptVersion]]
  aliases : Map[String, Int32]
}

///|
/// Create an empty [`PromptRegistry`].
pub fn PromptRegistry::new() -> PromptRegistry {
  { versions: Map([]), aliases: Map([]), }
}

///|
fn alias_key(name : String, label : String) -> String {
  name + "@" + label
}

///|
/// Commit a new immutable version under `name` and return its assigned
/// monotonically increasing version number (starting at `1`).
pub fn PromptRegistry::commit(
  self : PromptRegistry,
  name : String,
  template : String,
  variables~ : Array[String] = [],
  metadata~ : Map[String, String] = Map([]),
) -> PromptVersion {
  let list = self.versions.get(name).unwrap_or([])
  let ver = list.length() + 1
  let entry : PromptVersion = {
    name,
    version: ver,
    template,
    variables,
    metadata,
  }
  list.push(entry)
  self.versions.set(name, list)
  entry
}

///|
/// Atomically point environment `label` (e.g. `"prod"`, `"staging"`, `"canary"`)
/// to an existing committed `version`. Returns `false` if the version does not exist.
pub fn PromptRegistry::promote(
  self : PromptRegistry,
  name : String,
  version : Int32,
  label : String,
) -> Bool {
  match self.versions.get(name) {
    Some(list) =>
      if version >= 1 && version <= list.length() {
        self.aliases.set(alias_key(name, label), version)
        true
      } else {
        false
      }
    None => false
  }
}

///|
/// Fetch a specific version number, or `None` if absent.
pub fn PromptRegistry::get_version(
  self : PromptRegistry,
  name : String,
  version : Int32,
) -> PromptVersion? {
  match self.versions.get(name) {
    Some(list) =>
      if version >= 1 && version <= list.length() {
        Some(list[version - 1])
      } else {
        None
      }
    None => None
  }
}

///|
/// Resolve the prompt version currently assigned to environment `label`.
pub fn PromptRegistry::get_label(
  self : PromptRegistry,
  name : String,
  label : String,
) -> PromptVersion? {
  match self.aliases.get(alias_key(name, label)) {
    Some(ver) => self.get_version(name, ver)
    None => None
  }
}

///|
/// Total number of committed versions for `name`.
pub fn PromptRegistry::count(self : PromptRegistry, name : String) -> Int32 {
  self.versions.get(name).map(xs => xs.length()).unwrap_or(0)
}

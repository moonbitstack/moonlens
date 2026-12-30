///|
/// Errors raised by mechanistic interpretability hooks, patching, and lenses.
#derive(Eq, @debug.Debug)
pub(all) suberror Refused {
  MissingHook(String)
  ShapeMismatch(String)
  InvalidParam(String)
}

///|
pub impl Show for Refused with fn output(self, logger) {
  match self {
    MissingHook(m) => logger.write_string("Refused::MissingHook(\{m})")
    ShapeMismatch(m) => logger.write_string("Refused::ShapeMismatch(\{m})")
    InvalidParam(m) => logger.write_string("Refused::InvalidParam(\{m})")
  }
}

///|
/// Typed activation hook point inspired by TransformerLens naming.
#derive(Eq, Hash, @debug.Debug)
pub(all) enum HookPoint {
  ResidPre(Int32)
  ResidPost(Int32)
  AttnOut(Int32)
  MlpOut(Int32)
  Custom(String)
}

///|
/// Canonical string key for a [`HookPoint`].
pub fn HookPoint::key(self : HookPoint) -> String {
  match self {
    ResidPre(l) => "blocks.\{l}.hook_resid_pre"
    ResidPost(l) => "blocks.\{l}.hook_resid_post"
    AttnOut(l) => "blocks.\{l}.hook_attn_out"
    MlpOut(l) => "blocks.\{l}.hook_mlp_out"
    Custom(name) => name
  }
}

///|
/// Predicate filter controlling which hook points are captured to avoid OOM.
pub(open) trait HookFilter {
  fn keep(Self, HookPoint) -> Bool
}

///|
/// Cache mapping named hook keys to `@moonvec.NDArray` activations.
/// Supports `#alias("_[_]")` lookup syntax.
pub struct ActivationCache {
  entries : Map[String, @moonvec.NDArray]
}

///|
/// Create an empty [`ActivationCache`].
pub fn ActivationCache::new() -> ActivationCache {
  { entries: Map([]), }
}

///|
/// Record an activation tensor under `point`.
pub fn ActivationCache::record(
  self : ActivationCache,
  point : HookPoint,
  tensor : @moonvec.NDArray,
) -> Unit {
  self.entries[point.key()] = tensor
}

///|
/// Record an activation tensor only when accepted by `filter`.
pub fn ActivationCache::record_filtered(
  self : ActivationCache,
  point : HookPoint,
  tensor : @moonvec.NDArray,
  filter : &HookFilter,
) -> Bool {
  if filter.keep(point) {
    self.entries[point.key()] = tensor
    true
  } else {
    false
  }
}

///|
/// Retrieve an activation tensor by hook key.
pub fn ActivationCache::get(
  self : ActivationCache,
  key : String,
) -> @moonvec.NDArray? {
  self.entries.get(key)
}

///|
/// Index an activation tensor by hook key (panics if absent).
#alias("_[_]")
pub fn ActivationCache::at(
  self : ActivationCache,
  key : String,
) -> @moonvec.NDArray {
  self.entries.get(key).unwrap()
}

///|
/// Check whether `key` is stored in this cache.
pub fn ActivationCache::contains(self : ActivationCache, key : String) -> Bool {
  self.entries.contains(key)
}

///|
/// Number of captured activation tensors.
pub fn ActivationCache::len(self : ActivationCache) -> Int32 {
  self.entries.length()
}

///|
/// List all stored hook keys.
pub fn ActivationCache::keys(self : ActivationCache) -> Array[String] {
  let out : Array[String] = []
  for kv in self.entries {
    out.push(kv.0)
  }
  out
}

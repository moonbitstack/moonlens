///|
/// Constant-memory micro-batching buffer for high-throughput span ingestion.
pub struct SpanBatch {
  capacity : Int32
  spans : Array[@store.SpanRecord]
}

///|
/// Create a new [`SpanBatch`] that auto-flushes when reaching `capacity`.
pub fn SpanBatch::new(capacity~ : Int32 = 256) -> SpanBatch {
  let cap = if capacity < 1 { 1 } else { capacity }
  { capacity: cap, spans: [], }
}

///|
/// Number of buffered spans waiting to flush.
pub fn SpanBatch::len(self : SpanBatch) -> Int32 {
  self.spans.length()
}

///|
/// Append a span into the buffer; flushes into `store` automatically when full.
/// Returns the number of spans flushed (`0` if still buffered).
pub fn SpanBatch::push(
  self : SpanBatch,
  store : &@store.LensStore,
  span : @store.SpanRecord,
) -> Int32 raise Refused {
  self.spans.push(span)
  if self.spans.length() >= self.capacity {
    self.flush(store)
  } else {
    0
  }
}

///|
/// Flush all buffered spans into `store` and clear the buffer.
pub fn SpanBatch::flush(
  self : SpanBatch,
  store : &@store.LensStore,
) -> Int32 raise Refused {
  let mut count : Int32 = 0
  for sp in self.spans {
    store.put_span(sp) catch {
      e => {
        self.spans.clear()
        raise Refused::StoreErr(Show::to_string(e))
      }
    }
    count = count + 1
  }
  self.spans.clear()
  count
}

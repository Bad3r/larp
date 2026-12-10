//! Per-submission copy-queue dependency tracking and urgent/deferred copy
//! partitioning.
//!
//! Each host submission only needs to wait for copy-queue batches whose
//! destination byte spans overlap buffers or ranges that the submission reads
//! (or writes on the GPU), plus any bindless descriptor heap buffer views.
//! Copies queued ahead of the submission are split into urgent copies (which
//! the submission needs, plus transitive WAW predecessors) and deferred copies
//! (sent after urgent copies so the submission's queue does not stall behind
//! unrelated uploads).

use super::{FastMap, HostList, Spans};

pub(super) const COPY_QUEUE_MAIN: usize = 0;
pub(super) const COPY_QUEUE_PIECES: usize = 1;
pub(super) const COPY_QUEUE_COUNT: usize = 2;

/// Sorts and merges overlapping or adjacent `[start, end)` byte ranges in place.
pub(super) fn join_u64_ranges(ranges: &mut Vec<(u64, u64)>) {
    if ranges.len() <= 1 {
        return;
    }
    ranges.sort_unstable();
    let mut write = 0;
    for read in 0..ranges.len() {
        let (start, end) = ranges[read];
        if write > 0 && start <= ranges[write - 1].1 {
            ranges[write - 1].1 = ranges[write - 1].1.max(end);
        } else {
            ranges[write] = (start, end);
            write += 1;
        }
    }
    ranges.truncate(write);
}

/// Whether any disjoint sorted range in `sorted` overlaps `[start, end)`.
pub(super) fn ranges_meet_u64(sorted: &[(u64, u64)], start: u64, end: u64) -> bool {
    if end <= start {
        return false;
    }
    let k = sorted.partition_point(|r| r.1 <= start);
    sorted.get(k).is_some_and(|r| r.0 < end)
}

enum ReadRanges {
    Whole,
    Ranges(Vec<(u64, u64)>),
}

/// Destination buffer byte ranges and bindless view heaps touched by a
/// submission's command lists.
#[derive(Default)]
pub(super) struct CopyReads {
    direct: FastMap<usize, ReadRanges>,
    pub(super) heaps: Vec<u64>,
}

impl CopyReads {
    /// Builds the combined [`CopyReads`] across all command lists in `runs`.
    pub(super) fn of(runs: &[&HostList]) -> Self {
        let mut reads = Self::default();
        for list in runs {
            let deferred = list.deferred();
            for &(buf_raw, start, end) in &deferred.copy_ranges {
                if (start, end) == (0, u64::MAX) {
                    reads.add_whole(buf_raw);
                } else {
                    reads.add_range(buf_raw, start, end);
                }
            }
            for &heap in &deferred.heap_buffers {
                reads.add_heap(heap);
            }
        }
        reads.finalize();
        reads
    }

    /// Returns `true` when no buffer ranges and no bindless heaps were recorded.
    pub(super) fn is_empty(&self) -> bool {
        self.direct.is_empty() && self.heaps.is_empty()
    }

    /// Adds a destination byte range `[start, end)` on `buf_raw`.
    pub(super) fn add_range(&mut self, buf_raw: usize, start: u64, end: u64) {
        if end <= start {
            return;
        }
        match self.direct.entry(buf_raw) {
            std::collections::hash_map::Entry::Occupied(mut e) => {
                if let ReadRanges::Ranges(ranges) = e.get_mut() {
                    ranges.push((start, end));
                }
            }
            std::collections::hash_map::Entry::Vacant(e) => {
                e.insert(ReadRanges::Ranges(vec![(start, end)]));
            }
        }
    }

    /// Marks the whole buffer `buf_raw` as touched.
    pub(super) fn add_whole(&mut self, buf_raw: usize) {
        self.direct.insert(buf_raw, ReadRanges::Whole);
    }

    /// Adds a bound dynamic-resource descriptor heap ID if not already present.
    pub(super) fn add_heap(&mut self, heap_id: u64) {
        if !self.heaps.contains(&heap_id) {
            self.heaps.push(heap_id);
        }
    }

    /// Sorts and coalesces all recorded byte ranges for fast lookup.
    pub(super) fn finalize(&mut self) {
        for entry in self.direct.values_mut() {
            if let ReadRanges::Ranges(ranges) = entry {
                join_u64_ranges(ranges);
            }
        }
    }

    /// Whether `[start, end)` on `buf_raw` overlaps a directly recorded range.
    pub(super) fn meets_direct(&self, buf_raw: usize, start: u64, end: u64) -> bool {
        if end <= start {
            return false;
        }
        match self.direct.get(&buf_raw) {
            None => false,
            Some(ReadRanges::Whole) => true,
            Some(ReadRanges::Ranges(ranges)) => ranges_meet_u64(ranges, start, end),
        }
    }

    /// Whether `[start, end)` on `buf_raw` overlaps a directly recorded range or
    /// any view in the recorded bindless descriptor heaps (`heap_meets`).
    pub(super) fn meets_with(
        &self,
        buf_raw: usize,
        start: u64,
        end: u64,
        heap_meets: &mut dyn FnMut(usize, u64, u64) -> bool,
    ) -> bool {
        if end <= start {
            return false;
        }
        self.meets_direct(buf_raw, start, end)
            || (!self.heaps.is_empty() && heap_meets(buf_raw, start, end))
    }
}

/// Lazily builds and caches a submission's [`CopyReads`] on first actual use.
pub(super) struct LazyCopyReads<'a> {
    runs: &'a [&'a HostList],
    built: Option<CopyReads>,
}

impl<'a> LazyCopyReads<'a> {
    pub(super) fn new(runs: &'a [&'a HostList]) -> Self {
        Self { runs, built: None }
    }

    /// Returns the built [`CopyReads`], if already constructed.
    pub(super) fn as_built(&self) -> Option<&CopyReads> {
        self.built.as_ref()
    }

    pub(super) fn get(&mut self) -> &CopyReads {
        self.built.get_or_insert_with(|| CopyReads::of(self.runs))
    }
}

/// A coalesced destination byte span written at copy-queue fence `fence`.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(super) struct CopySpan {
    pub(super) fence: u64,
    pub(super) dst_raw: usize,
    pub(super) start: u64,
    pub(super) end: u64,
}

/// Per-copy-queue history of in-flight destination byte spans, ordered by
/// monotonically non-decreasing `fence`.
#[derive(Default)]
pub(super) struct CopyTracker {
    entries: std::collections::VecDeque<CopySpan>,
}

impl CopyTracker {
    pub(super) fn is_empty(&self) -> bool {
        self.entries.is_empty()
    }

    /// Whether any tracked span has a fence strictly above `already_waited`.
    pub(super) fn has_above(&self, already_waited: u64) -> bool {
        self.entries
            .back()
            .is_some_and(|e| e.fence > already_waited)
    }

    /// Drops entries whose copy fence has already completed (`fence <= completed`).
    pub(super) fn prune(&mut self, completed: u64) {
        while self.entries.front().is_some_and(|e| e.fence <= completed) {
            self.entries.pop_front();
        }
    }

    /// Records the destination spans written in a copy batch signalled at `fence`.
    /// Adjacent and overlapping spans on the same destination buffer are coalesced.
    pub(super) fn record_batch(
        &mut self,
        fence: u64,
        spans: impl Iterator<Item = (usize, u64, u64)>,
    ) {
        let mut raw: Vec<(usize, u64, u64)> =
            spans.filter(|&(_, start, end)| end > start).collect();
        if raw.is_empty() {
            return;
        }
        raw.sort_unstable();
        let mut cur = raw[0];
        for (dst, start, end) in raw.into_iter().skip(1) {
            if dst == cur.0 && start <= cur.2 {
                cur.2 = cur.2.max(end);
            } else {
                self.entries.push_back(CopySpan {
                    fence,
                    dst_raw: cur.0,
                    start: cur.1,
                    end: cur.2,
                });
                cur = (dst, start, end);
            }
        }
        self.entries.push_back(CopySpan {
            fence,
            dst_raw: cur.0,
            start: cur.1,
            end: cur.2,
        });
    }

    /// Returns the highest fence value above `already_waited` whose batch wrote
    /// a span matching `reads_meets`, or `0` if none matches.
    pub(super) fn needed_fence(
        &self,
        already_waited: u64,
        mut reads_meets: impl FnMut(usize, u64, u64) -> bool,
    ) -> u64 {
        if !self.has_above(already_waited) {
            return 0;
        }
        for e in self.entries.iter().rev() {
            if e.fence <= already_waited {
                break;
            }
            if reads_meets(e.dst_raw, e.start, e.end) {
                return e.fence;
            }
        }
        0
    }
}

/// Result of partitioning an ordered copy batch into urgent vs deferred uploads.
#[derive(Debug, PartialEq, Eq)]
pub(super) enum CopyPartition {
    /// No copy overlapped the submission's reads; no partition buffers allocated.
    AllDeferred,
    /// At least one copy overlapped (or is a transitive WAW predecessor).
    Split {
        urgent: Vec<usize>,
        deferred: Vec<usize>,
        is_urgent: Vec<bool>,
    },
}

/// Splits `n` ordered copy descriptors (`info(i) = (dst_raw, at, end)`) into
/// [`CopyPartition::AllDeferred`] (zero allocations when nothing overlaps) or
/// [`CopyPartition::Split`] `(urgent, deferred, is_urgent)` index lists and
/// membership mask, preserving relative order in each.
///
/// Any copy that overlaps `reads_meets` is urgent, and any earlier copy whose
/// destination bytes overlap a later urgent copy is also marked urgent so
/// splitting never inverts write-after-write (WAW) order across the two batches.
pub(super) fn partition_copies(
    n: usize,
    info: impl Fn(usize) -> (usize, u64, u64),
    mut reads_meets: impl FnMut(usize, u64, u64) -> bool,
) -> CopyPartition {
    if n == 0 {
        return CopyPartition::AllDeferred;
    }
    let mut is_urgent: Option<Vec<bool>> = None;
    let mut urgent_spans: FastMap<usize, Spans> = FastMap::default();
    let mut scratch = Vec::new();
    for i in (0..n).rev() {
        let (dst, at, end) = info(i);
        if end <= at {
            continue;
        }
        let needed = reads_meets(dst, at, end)
            || (is_urgent.is_some() && urgent_spans.get(&dst).is_some_and(|s| s.meets(at, end)));
        if needed {
            is_urgent.get_or_insert_with(|| vec![false; n])[i] = true;
            urgent_spans
                .entry(dst)
                .or_default()
                .add(at, end, &mut scratch);
        }
    }
    let Some(is_urgent) = is_urgent else {
        return CopyPartition::AllDeferred;
    };
    let mut urgent = Vec::new();
    let mut deferred = Vec::new();
    for (i, &u) in is_urgent.iter().enumerate() {
        if u {
            urgent.push(i);
        } else {
            deferred.push(i);
        }
    }
    CopyPartition::Split {
        urgent,
        deferred,
        is_urgent,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn copy_reads_coalesces_ranges_and_handles_whole_buffers() {
        let mut reads = CopyReads::default();
        reads.add_range(1, 20, 30);
        reads.add_range(1, 10, 20);
        reads.add_range(1, 15, 25);
        reads.add_range(1, 40, 40); // empty: ignored
        reads.add_range(2, 100, 200);
        reads.add_whole(2);
        reads.add_range(2, 50, 60); // whole stays whole
        reads.add_heap(0xDEAD);
        reads.add_heap(0xDEAD);
        reads.finalize();

        assert!(!reads.is_empty());
        assert_eq!(reads.heaps, [0xDEAD]);
        assert!(reads.meets_direct(1, 5, 11));
        assert!(reads.meets_direct(1, 29, 35));
        assert!(!reads.meets_direct(1, 30, 40));
        assert!(!reads.meets_direct(1, 20, 20));
        assert!(reads.meets_direct(2, 0, 1));
        assert!(reads.meets_direct(2, u64::MAX - 1, u64::MAX));
        assert!(!reads.meets_direct(3, 0, 100));

        // Heap callback only triggers when direct ranges miss and heaps are present.
        assert!(reads.meets_with(3, 8, 16, &mut |b, s, e| (b, s, e) == (3, 8, 16)));
        assert!(!reads.meets_with(3, 8, 8, &mut |_, _, _| true));
    }

    #[test]
    fn typed_view_slack_orders_overlapping_uploads_only() {
        use crate::descriptor::View;
        use crate::descriptor::host::{buffer_copy_dependency_tail, buffer_range, made_buffer_dep_count};

        let mut resource = [0; 14];
        resource[0] = 1;
        let mut srv_words = [0; 16];
        srv_words[..7].copy_from_slice(&[42, 1, 0x1688, 0, 0, 0, 7200]);
        let mut uav_words = [0; 16];
        uav_words[..5].copy_from_slice(&[42, 1, 0, 0, 7200]);
        let srv = View::Placed(false, resource, srv_words);
        let uav = View::Placed(true, resource, uav_words);
        let mut tracker = CopyTracker::default();
        let buffer = 1;
        tracker.record_batch(1, [(buffer, 28_800, 28_804)].into_iter());
        tracker.record_batch(2, [(buffer, 32_896, 32_900)].into_iter());

        // Direct SRV and UAV accesses include the tail, and the next upload
        // starts exactly at the exclusive end of that dependency.
        for view in [&srv, &uav] {
            let (offset, len) = buffer_range(view).unwrap();
            assert_eq!((offset, len), (0, 28_800));
            let tail = buffer_copy_dependency_tail(view, offset, len, 65_536);
            assert_eq!(tail, 4_096);
            assert_eq!(buffer_copy_dependency_tail(view, offset, len, 28_806), 4);
            assert_eq!(buffer_copy_dependency_tail(view, offset, len, 0), 0);
            assert_eq!(buffer_copy_dependency_tail(view, offset, len, 3), 0);

            let mut direct = CopyReads::default();
            direct.add_range(buffer, offset, offset + len + tail);
            direct.finalize();
            assert_eq!(tracker.needed_fence(0, |b, s, e| direct.meets_direct(b, s, e)), 1);
        }

        // Bindless uses the host's element count for an exact ranged pick,
        // while raw windows and untracked copies retain their nominal count.
        let bound_count = made_buffer_dep_count(7200, 8224, false, true);
        assert_eq!(made_buffer_dep_count(7200, 7201, false, true), 7201);
        assert_eq!(made_buffer_dep_count(0, 0, false, true), 0);
        assert_eq!(made_buffer_dep_count(7200, 8224, true, true), 7200);
        assert_eq!(made_buffer_dep_count(7200, 8224, false, false), 7200);
        let mut bindless = CopyReads::default();
        bindless.add_heap(42);
        bindless.finalize();
        let bindless_ranges = [(0, u64::from(bound_count) * 4)];
        let mut heap_meets = crate::draw::test_span_heap_predicate(buffer, 0, &bindless_ranges);
        assert_eq!(tracker.needed_fence(0, |b, s, e| bindless.meets_with(b, s, e, &mut heap_meets)), 1);

        let empty = View::Constant(0, 0);
        assert_eq!(buffer_copy_dependency_tail(&empty, 0, 0, 65_536), 0);
        assert_eq!(buffer_copy_dependency_tail(&srv, 0, 0, 65_536), 0);
        uav_words[0] = 39; // R32_TYPELESS
        uav_words[8] = 1; // D3D12_BUFFER_UAV_FLAG_RAW
        let raw = View::Placed(true, resource, uav_words);
        assert_eq!(buffer_copy_dependency_tail(&raw, 0, 28_800, 65_536), 0);
        srv_words[0] = 0; // DXGI_FORMAT_UNKNOWN
        srv_words[7] = 4;
        let structured = View::Placed(false, resource, srv_words);
        assert_eq!(buffer_copy_dependency_tail(&structured, 0, 28_800, 65_536), 0);
    }

    #[test]
    fn copy_tracker_records_prunes_and_returns_highest_matching_fence() {
        let mut tracker = CopyTracker::default();
        assert!(tracker.is_empty());
        assert_eq!(tracker.needed_fence(0, |_, _, _| true), 0);

        tracker.record_batch(1, [(10, 0, 16), (10, 16, 32), (20, 0, 8)].into_iter());
        tracker.record_batch(2, [(10, 64, 96)].into_iter());
        tracker.record_batch(3, [(30, 0, 16)].into_iter());

        // Batch 1 spans on buf 10 coalesced to [0, 32).
        assert_eq!(tracker.entries.len(), 4);
        assert_eq!(
            tracker.entries[0],
            CopySpan {
                fence: 1,
                dst_raw: 10,
                start: 0,
                end: 32
            }
        );

        // Reads on buf 10 [60, 68) match fence 2 (ignores fence 3 on buf 30).
        assert_eq!(
            tracker.needed_fence(0, |b, s, e| b == 10 && s < 68 && e > 60),
            2
        );
        // Reads on buf 10 [0, 32) and buf 30 [0, 16) match fence 3 (highest).
        assert_eq!(tracker.needed_fence(0, |b, _, _| b == 10 || b == 30), 3);
        // Cutoff at already_waited = 2 skips fence 1 and 2.
        assert_eq!(tracker.needed_fence(2, |b, _, _| b == 10), 0);

        tracker.prune(2);
        assert_eq!(tracker.entries.len(), 1);
        assert_eq!(tracker.entries[0].fence, 3);
        tracker.prune(3);
        assert!(tracker.is_empty());
    }

    #[test]
    fn partition_copies_preserves_transitive_waw_and_leaves_newer_disjoint_deferred() {
        // 0: dst=1 [0..16)   -> WAW with 2, must be urgent
        // 1: dst=1 [32..48)  -> disjoint from reads and 2/3, deferred
        // 2: dst=1 [8..24)   -> WAW with 3, must be urgent
        // 3: dst=1 [20..32)  -> directly read ([24..28)), must be urgent
        // 4: dst=1 [0..16)   -> newer write over [0..16) AFTER 0 & 2, NOT read: stays deferred!
        let copies = [
            (1usize, 0u64, 16u64),
            (1, 32, 48),
            (1, 8, 24),
            (1, 20, 32),
            (1, 0, 16),
        ];
        let CopyPartition::Split {
            urgent,
            deferred,
            is_urgent,
        } = partition_copies(
            copies.len(),
            |i| copies[i],
            |dst, s, e| dst == 1 && s < 28 && e > 24,
        )
        else {
            panic!("expected Split partition");
        };
        assert_eq!(urgent, [0, 2, 3]);
        assert_eq!(deferred, [1, 4]);
        assert_eq!(is_urgent, [true, false, true, true, false]);
    }

    #[test]
    fn partition_copies_handles_edge_cases_and_fuzz_preserves_byte_order() {
        assert_eq!(
            partition_copies(0, |_| unreachable!(), |_, _, _| true),
            CopyPartition::AllDeferred
        );

        let all = [(1usize, 0u64, 8u64), (1, 8, 16)];
        assert_eq!(
            partition_copies(2, |i| all[i], |_, _, _| true),
            CopyPartition::Split {
                urgent: vec![0, 1],
                deferred: vec![],
                is_urgent: vec![true, true],
            }
        );
        assert_eq!(
            partition_copies(2, |i| all[i], |_, _, _| false),
            CopyPartition::AllDeferred
        );

        let mut seed = 0x51A7_9C2B_1004_77D3u64;
        let mut next = || {
            seed ^= seed << 13;
            seed ^= seed >> 7;
            seed ^= seed << 17;
            seed
        };

        for _ in 0..500 {
            let n = (next() % 40) as usize;
            let copies: Vec<(usize, u64, u64)> = (0..n)
                .map(|_| {
                    let dst = (next() % 3) as usize;
                    let at = next() % 64;
                    let len = 1 + (next() % 16);
                    (dst, at, at + len)
                })
                .collect();
            let read_dst = (next() % 3) as usize;
            let read_a = next() % 64;
            let read_b = read_a + 1 + (next() % 16);

            let (urgent, deferred) = match partition_copies(
                copies.len(),
                |i| copies[i],
                |dst, s, e| dst == read_dst && s < read_b && e > read_a,
            ) {
                CopyPartition::AllDeferred => (Vec::new(), (0..n).collect()),
                CopyPartition::Split {
                    urgent,
                    deferred,
                    is_urgent,
                } => {
                    for (idx, &flag) in is_urgent.iter().enumerate() {
                        assert_eq!(flag, urgent.binary_search(&idx).is_ok());
                    }
                    (urgent, deferred)
                }
            };

            // Reassemble `[urgent..., deferred...]` and compare byte-for-byte
            // final writers against the original `[0..n)` order.
            let mut orig_state = [[usize::MAX; 80]; 3];
            for (i, &(dst, s, e)) in copies.iter().enumerate() {
                for b in s..e {
                    orig_state[dst][b as usize] = i;
                }
            }

            let mut split_state = [[usize::MAX; 80]; 3];
            for &i in urgent.iter().chain(&deferred) {
                let (dst, s, e) = copies[i];
                for b in s..e {
                    split_state[dst][b as usize] = i;
                }
            }
            assert_eq!(split_state, orig_state);

            for &i in &deferred {
                let (dst, s, e) = copies[i];
                assert!(!(dst == read_dst && s < read_b && e > read_a));
            }
        }
    }

    #[test]
    fn gap_between_two_heap_views_stays_deferred_while_whole_buffer_matches() {
        let buf_fed = 0xCAFE_0000usize;
        let buf_whole = 0xCAFE_1000usize;
        let mut reads = CopyReads::default();
        reads.add_range(buf_fed, 1024, 1088);
        reads.add_whole(buf_whole);
        reads.add_range(buf_whole, 0, 16);
        let buf_promoted = 0xCAFE_2000usize;
        reads.add_range(buf_promoted, 128, 256);
        reads.add_whole(buf_promoted);
        reads.add_heap(42);
        reads.finalize();

        let mut heap_meets =
            crate::draw::test_span_heap_predicate(buf_fed, 0x1000_0000, &[(0, 64), (256, 320)]);

        // Direct read, both disjoint heap views, and whole-buffer match.
        assert!(reads.meets_with(buf_fed, 0, 64, &mut heap_meets));
        assert!(reads.meets_with(buf_fed, 256, 320, &mut heap_meets));
        assert!(reads.meets_with(buf_fed, 1024, 1088, &mut heap_meets));
        assert!(reads.meets_with(buf_whole, 4096, 8192, &mut heap_meets));
        assert!(!reads.meets_with(buf_whole, 10, 10, &mut heap_meets));
        assert!(reads.meets_with(buf_promoted, 0, 4, &mut heap_meets));

        // An upload in the gap between the two fed-heap views does not match.
        assert!(!reads.meets_with(buf_fed, 64, 256, &mut heap_meets));

        // Verify partition_copies keeps the gap upload in `deferred` while
        // marking the heap-covered upload `urgent`.
        let copies = [(buf_fed, 64u64, 256u64), (buf_fed, 256, 320)];
        let CopyPartition::Split {
            urgent,
            deferred,
            is_urgent,
        } = partition_copies(
            copies.len(),
            |i| copies[i],
            |dst, s, e| reads.meets_with(dst, s, e, &mut heap_meets),
        )
        else {
            panic!("expected Split partition");
        };
        assert_eq!(urgent, [1]);
        assert_eq!(deferred, [0]);
        assert_eq!(is_urgent, [false, true]);
    }
}

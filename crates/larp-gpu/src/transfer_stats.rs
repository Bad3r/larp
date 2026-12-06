//! Opt-in title-queue submission counters (`LARP_TRANSFER_STATS=1`):
//! calls and recorded commands, logged every 10 s. They are observations,
//! not GPU timings or completions.

use std::collections::BTreeMap;
use std::sync::{Mutex, OnceLock};
use std::time::Duration;

use crate::object::This;

/// What one title queue was given since the last report.
#[derive(Default)]
struct Counts {
    submits: u64,
    lists: u64,
    buffer: u64,
    bytes: u64,
    resource: u64,
    texture: u64,
}

/// The counts since the last report: by title queue and kind, and the
/// layer's own copy lists.
#[derive(Default)]
struct State {
    queues: BTreeMap<(usize, u32), Counts>,
    internal_lists: u64,
    internal_copies: u64,
    internal_bytes: u64,
}

static STATE: OnceLock<Mutex<State>> = OnceLock::new();
static ENABLED: OnceLock<bool> = OnceLock::new();

/// Whether the counters run (`LARP_TRANSFER_STATS=1`). The first call
/// starts the reporter thread.
pub(crate) fn enabled() -> bool {
    *ENABLED.get_or_init(|| {
        let on = std::env::var_os("LARP_TRANSFER_STATS").is_some_and(|v| v == "1");
        if on {
            STATE.get_or_init(Default::default);
            let spawned = std::thread::Builder::new()
                .name("transfer-stats".into())
                .spawn(report);
            if let Err(e) = spawned {
                tracing::warn!(error = %e, "transfer stats: reporter thread could not start");
            }
        }
        on
    })
}

fn state() -> std::sync::MutexGuard<'static, State> {
    STATE
        .get_or_init(Default::default)
        .lock()
        .unwrap_or_else(|e| e.into_inner())
}

/// Logs and resets the counts every 10 s.
fn report() {
    loop {
        std::thread::sleep(Duration::from_secs(10));
        let snapshot = std::mem::take(&mut *state());
        let queues = snapshot
            .queues
            .iter()
            .map(|((id, kind), c)| {
                format!(
                    "{id:#x}/kind{kind}:submit={} lists={} buf={} buf_bytes={} resource={} texture={}",
                    c.submits, c.lists, c.buffer, c.bytes, c.resource, c.texture
                )
            })
            .collect::<Vec<_>>()
            .join("; ");
        tracing::info!(
            "transfer stats 10s: title=[{}] internal_copy_lists={} internal_copies={} internal_bytes={} \
             (calls and recorded commands; not GPU completion)",
            queues,
            snapshot.internal_lists,
            snapshot.internal_copies,
            snapshot.internal_bytes
        );
    }
}

/// The title submitted `lists` on queue `id` of `kind`.
pub(crate) fn submitted(id: usize, kind: u32, lists: &[This]) {
    if !enabled() {
        return;
    }
    let mut counts = [0u64; 4];
    for &list in lists {
        for (sum, n) in counts.iter_mut().zip(crate::list::transfer_counts(list)) {
            *sum = sum.saturating_add(n);
        }
    }
    let mut state = state();
    let c = state.queues.entry((id, kind)).or_default();
    c.submits += 1;
    c.lists += lists.len() as u64;
    c.buffer += counts[0];
    c.bytes += counts[1];
    c.resource += counts[2];
    c.texture += counts[3];
}

/// The layer sent one copy list of its own with `copies` copies of
/// `bytes` in all.
pub(crate) fn internal_copy(copies: u64, bytes: u64) {
    if !enabled() {
        return;
    }
    let mut state = state();
    state.internal_lists += 1;
    state.internal_copies += copies;
    state.internal_bytes += bytes;
}

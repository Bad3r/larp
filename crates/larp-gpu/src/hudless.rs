//! The colour of a presented frame without the title's interface, for
//! frame generation's UI exclusion (DLSS-G's `DLSSG.HUDLess`, FSR's
//! `hudless`): where the interface is drawn into the texture the title
//! presents by one triangle of the interface composite, the texture as it
//! is before that draw is copied into one of our textures in front of it,
//! and the present after the list's submission tags the frame with the
//! copy. Mirrors `victory-gpu`'s `streamline.rs` hudless capture.
//!
//! A copy is recorded by [`before_target_draw`], called from
//! `crate::draw` before a draw into a single colour target with no
//! depth, while frame generation is on ([`wanted`]): the target is one
//! the title presents ([`SHOWN`]) and the draw is the title's interface
//! composite ([`INTERFACE_COMPOSITE`]; `triangle`: one triangle, one
//! instance). One copy a list ([`crate::host::HostList::hudless`]); a
//! list that recorded one has it taken at its submission
//! ([`submitted`], from `crate::host`), and the present of its target
//! ([`presented`], from `crate::dlssfg`) takes the first copy submitted
//! for it since the target's last present.

use std::sync::atomic::{AtomicBool, AtomicU32, AtomicU64, AtomicUsize, Ordering};
use std::sync::{Arc, Mutex, MutexGuard};

use windows::Win32::Graphics::Direct3D12::{
    D3D12_RESOURCE_DIMENSION_TEXTURE2D, D3D12_RESOURCE_FLAG_NONE, D3D12_RESOURCE_STATE_COPY_DEST,
    D3D12_RESOURCE_STATE_NON_PIXEL_SHADER_RESOURCE, D3D12_RESOURCE_STATES, ID3D12Resource,
};
use windows::core::Interface;

use crate::host::HostList;
use crate::object::This;
use crate::pipeline::host::HostPipeline;

/// The title's interface composite where the interface is no plane of the
/// present: one triangle that blends the interface target over the
/// frame's colour, the frame's last draw into the texture it presents.
/// The hashes are the shaders' content hashes (`pipeline.rs` `Shader::hash`,
/// blake3's first 16 hex digits), as `victory-gpu` names the same draw.
pub(crate) const INTERFACE_COMPOSITE: [&str; 2] = ["0602c2384acbb3b2", "a78d088fa55aa495"];

/// Rest state of our HUD-less copies (`0x40`, compute/non-pixel shader read),
/// matching `slfg::INPUT_STATE`, NGX DLSS-G, and `fsrfg`'s `STATE_COMPUTE_READ`.
pub(crate) const HUDLESS_REST: D3D12_RESOURCE_STATES = D3D12_RESOURCE_STATE_NON_PIXEL_SHADER_RESOURCE;

/// Number of textures in the HUD-less copy ring (sized for deep MFG / Streamline queues).
const RING_SIZE: usize = 12;

/// Whether draws are looked at for the colour without the interface:
/// frame generation is on (`crate::dlssfg` or `crate::slfg`), and the capture
/// has not been switched off with `LARP_FG_HUDLESS=0` (the escape hatch if
/// the composite detection ever misbehaves on a machine).
#[inline]
pub(crate) fn wanted() -> bool {
    static OFF: AtomicBool = AtomicBool::new(false);
    static CHECKED: AtomicBool = AtomicBool::new(false);
    if !CHECKED.load(Ordering::Relaxed) {
        let off = std::env::var("LARP_FG_HUDLESS")
            .is_ok_and(|v| matches!(v.trim(), "0" | "off" | "false" | "no"));
        OFF.store(off, Ordering::Relaxed);
        CHECKED.store(true, Ordering::Relaxed);
        if off {
            tracing::info!("hudless: LARP_FG_HUDLESS=0, interface capture off");
        }
    }
    !OFF.load(Ordering::Relaxed)
        && (crate::dlssfg::generated_each() != 0
            || (crate::slfg::live() && crate::dlssfg::asked_count() != 0))
}

/// The host textures of the last presents (their addresses): the textures
/// the title presents (it has two, in turn).
static SHOWN: [AtomicUsize; 4] = [const { AtomicUsize::new(0) }; 4];
static SHOWN_NEXT: AtomicU32 = AtomicU32::new(0);

/// A hudless copy returned by [`presented`] together with its GPU-busy token.
/// Dropping it releases the caller's hold on the pool slot; the title's
/// recording [`HostList`] also holds a clone until that list finishes on the GPU.
#[derive(Clone)]
pub(crate) struct HudlessCopy {
    pub(crate) texture: ID3D12Resource,
    _busy: Arc<()>,
}

/// One slot in the 4-texture pool, paired with a ref-counted GPU-busy token.
struct Slot<R> {
    resource: R,
    raw: usize,
    busy: Arc<()>,
}

/// A copy of a presented texture taken in front of the interface composite.
struct CopiedEntry<R> {
    id: u64,
    /// The host texture copied (its address).
    target: usize,
    raw: usize,
    resource: R,
    busy: Arc<()>,
}

type Copied = CopiedEntry<ID3D12Resource>;

/// The copies recorded in lists not submitted yet, and those submitted and
/// not presented yet, in submission order.
static HUD_PENDING: Mutex<Vec<Copied>> = Mutex::new(Vec::new());
static HUD_SUBMITTED: Mutex<Vec<Copied>> = Mutex::new(Vec::new());
static HUD_NEXT_ID: AtomicU64 = AtomicU64::new(0);

/// The textures the copies go to in turn (a present reads one while later
/// lists may already be recorded), with their size and format.
struct HudlessTextures {
    size: [u32; 2],
    format: i32,
    slots: [Slot<ID3D12Resource>; RING_SIZE],
}

static HUD_TEXTURES: Mutex<Option<HudlessTextures>> = Mutex::new(None);

// Since the last line about it (every ten seconds): copies recorded,
// presents tagged with one, presents with frame generation on that had
// none, composite draws, those after a copy in their list, draws of other
// pipelines into a presented texture, copies with no free texture.
static HUD_COUNTS: [AtomicU64; 7] = [const { AtomicU64::new(0) }; 7];
const HUD_COPIES: usize = 0;
const HUD_TAGGED: usize = 1;
const HUD_MISSING: usize = 2;
const HUD_COMPOSITES: usize = 3;
const HUD_AGAIN: usize = 4;
const HUD_OTHERS: usize = 5;
const HUD_BUSY: usize = 6;

fn lock<T>(mutex: &Mutex<T>) -> MutexGuard<'_, T> {
    mutex.lock().unwrap_or_else(|e| e.into_inner())
}

/// What the card's time in the copy [`before_target_draw`] records goes
/// under (`crate::cardzones`): the draw behind it takes a mark of its own.
pub(crate) const CARD_COPY: &str =
    "layer: frame generation's copy of the colour without the interface";

/// Before a draw of `pipeline` into `target` alone (no depth), with frame
/// generation: if `target` is a texture the title presents and the draw is
/// the title's interface composite ([`INTERFACE_COMPOSITE`]; `triangle`:
/// one triangle, one instance), the target as it is now, the frame
/// without the interface, is copied into a texture of ours, recorded into
/// `list` in front of the draw; the present after the list's submission
/// takes it as the colour without the interface. One copy a list. Other
/// pipelines that draw into a presented texture are named in the log once
/// each with their shader hashes: the interface is in the copy if one of
/// them draws it before the composite, and the hashes say whether the
/// composite's are [`INTERFACE_COMPOSITE`]'s.
pub(crate) fn before_target_draw(list: &HostList, target: This, pipeline: &HostPipeline, triangle: bool) {
    let Some(texture) = crate::resource::host_resource(target) else { return };
    let shown = texture.as_raw() as usize;
    if !SHOWN.iter().any(|s| s.load(Ordering::Relaxed) == shown) {
        return;
    }
    let composite =
        triangle && INTERFACE_COMPOSITE.iter().all(|hash| pipeline.stages.iter().any(|s| s.shader.hash == *hash));
    if !composite {
        HUD_COUNTS[HUD_OTHERS].fetch_add(1, Ordering::Relaxed);
        static SEEN: Mutex<Vec<usize>> = Mutex::new(Vec::new());
        let key = std::ptr::from_ref(pipeline) as usize;
        let mut seen = lock(&SEEN);
        if !seen.contains(&key) && seen.len() < 24 {
            seen.push(key);
            let hashes: Vec<&str> = pipeline.stages.iter().map(|s| s.shader.hash.as_str()).collect();
            tracing::info!(
                pipeline = %pipeline.name,
                state = %pipeline.state,
                triangle,
                hashes = ?hashes,
                after_the_copy_in_its_list = list.hudless() != 0,
                "frame generation: this pipeline draws into the texture the title presents (the scene's \
                 composite does; an interface drawn here before the interface composite would be in the \
                 colour without the interface)"
            );
        }
        return;
    }
    HUD_COUNTS[HUD_COMPOSITES].fetch_add(1, Ordering::Relaxed);
    if list.hudless() != 0 {
        HUD_COUNTS[HUD_AGAIN].fetch_add(1, Ordering::Relaxed);
        return;
    }
    let id = HUD_NEXT_ID.fetch_add(1, Ordering::Relaxed) + 1;
    // The target's host copy and the layout it is in at this point of the
    // list's recording: the copy's barriers bracket from and back to it.
    let Some(host_texture) = crate::resource::host_copy(target) else { return };
    let Some(layout) = list.layout_now(&host_texture) else {
        static SAID: AtomicBool = AtomicBool::new(false);
        if !SAID.swap(true, Ordering::Relaxed) {
            tracing::warn!(
                "frame generation: the presented texture has more than one subresource; no colour without \
                 the interface is copied for it (said once)"
            );
        }
        return;
    };
    let Some((copy, busy)) = hudless_texture(texture, id) else { return };
    crate::cardzones::own(list, CARD_COPY);
    // To a layout that holds the copy's read, the copy, back to the layout
    // the draw's own preparation finds it in.
    let [to, back] = crate::barriers::around(texture, crate::barriers::WHOLE, layout, crate::barriers::ACCESS_COPY_SOURCE);
    crate::barriers::record_textures(&list.list, std::slice::from_ref(&to));
    // SAFETY: an open list; the source is in a copy-source layout in it,
    // ours transitions from HUDLESS_REST to COPY_DEST and back; same size,
    // one level, formats of one family.
    unsafe {
        list.list.ResourceBarrier(&[crate::host::transition(
            &copy,
            HUDLESS_REST,
            D3D12_RESOURCE_STATE_COPY_DEST,
        )]);
        list.list.CopyResource(&copy, texture);
        list.list.ResourceBarrier(&[crate::host::transition(
            &copy,
            D3D12_RESOURCE_STATE_COPY_DEST,
            HUDLESS_REST,
        )]);
    }
    crate::barriers::record_textures(&list.list, std::slice::from_ref(&back));
    list.keep(&copy);
    // The host copy and slot busy token outlive the title's release of its
    // resource until the recording list finishes on the GPU and resets.
    list.hold(Box::new((host_texture, busy.clone())));
    let raw = copy.as_raw() as usize;
    let mut pending = lock(&HUD_PENDING);
    push_pending(&mut pending, CopiedEntry { id, target: shown, raw, resource: copy, busy });
    drop(pending);
    list.mark_hudless(id);
    HUD_COUNTS[HUD_COPIES].fetch_add(1, Ordering::Relaxed);
    static ONCE: AtomicBool = AtomicBool::new(false);
    if !ONCE.swap(true, Ordering::Relaxed) {
        // SAFETY: a live texture.
        let desc = unsafe { texture.GetDesc() };
        tracing::info!(
            width = desc.Width,
            height = desc.Height,
            format = desc.Format.0,
            pipeline = %pipeline.name,
            state = %pipeline.state,
            "frame generation: the colour without the interface is copied in front of the title's \
             interface composite (first time)"
        );
    }
}

fn pick_free_slot<R: Clone>(
    slots: &[Slot<R>],
    pending: &[CopiedEntry<R>],
    submitted: &[CopiedEntry<R>],
    id: u64,
) -> Option<(R, Arc<()>)> {
    // A slot is busy while any external guard (`HostList::hold`, `HUD_PENDING`,
    // `HUD_SUBMITTED`, or `dlssfg::Presenting::retiring` / `slfg::State::kept`
    // via `HudlessCopy`) is alive, or while a pending/submitted entry names its
    // resource.
    let busy = |slot: &Slot<R>| {
        Arc::strong_count(&slot.busy) > 1
            || pending.iter().chain(submitted.iter()).any(|c| c.raw == slot.raw)
    };
    for i in 0..slots.len() {
        let pick = (id as usize + i) % slots.len();
        if !busy(&slots[pick]) {
            return Some((slots[pick].resource.clone(), slots[pick].busy.clone()));
        }
    }
    None
}

fn push_pending<R>(pending: &mut Vec<CopiedEntry<R>>, entry: CopiedEntry<R>) {
    let id = entry.id;
    pending.retain(|c| id.saturating_sub(c.id) < 16);
    pending.push(entry);
}

fn mark_submitted<R>(pending: &mut Vec<CopiedEntry<R>>, submitted: &mut Vec<CopiedEntry<R>>, id: u64) {
    let at = pending.iter().position(|c| c.id == id);
    if let Some(copied) = at.map(|i| pending.swap_remove(i)) {
        if submitted.len() >= 8 {
            submitted.remove(0);
        }
        submitted.push(copied);
    }
}

fn take_presented<R>(submitted: &mut Vec<CopiedEntry<R>>, shown_addr: usize) -> Option<(R, Arc<()>)> {
    let first = submitted.iter().position(|c| c.target == shown_addr).map(|i| submitted.remove(i));
    submitted.retain(|c| c.target != shown_addr);
    first.map(|c| (c.resource, c.busy))
}

/// One of the four textures the colour without the interface is copied to
/// (the first of them, from `id` on, that no GPU-busy token or pending or
/// submitted copy still names), made like `target` in the swap chain's format;
/// `None` if `target` is no plain 2D texture of a format that is shown, or all
/// four are in use.
fn hudless_texture(target: &ID3D12Resource, id: u64) -> Option<(ID3D12Resource, Arc<()>)> {
    // SAFETY: a live texture.
    let desc = unsafe { target.GetDesc() };
    let plain = desc.Dimension == D3D12_RESOURCE_DIMENSION_TEXTURE2D
        && desc.DepthOrArraySize == 1
        && desc.MipLevels == 1
        && desc.SampleDesc.Count == 1;
    let format = crate::host::swap_format(desc.Format).filter(|_| plain);
    let Some(format) = format else {
        static SAID: AtomicBool = AtomicBool::new(false);
        if !SAID.swap(true, Ordering::Relaxed) {
            tracing::warn!(
                format = desc.Format.0,
                levels = desc.MipLevels,
                samples = desc.SampleDesc.Count,
                "frame generation: the presented texture cannot be copied for the colour without the \
                 interface; none is tagged (said once)"
            );
        }
        return None;
    };
    let size = [desc.Width as u32, desc.Height];
    let mut slot = lock(&HUD_TEXTURES);
    if slot.as_ref().is_none_or(|t| t.size != size || t.format != format.0) {
        let mut ours = desc;
        ours.Format = format;
        ours.Flags = D3D12_RESOURCE_FLAG_NONE;
        ours.Alignment = 0;
        let slots = (0..RING_SIZE)
            .map(|_| {
                let resource = crate::dlssfg::texture(&ours, HUDLESS_REST)?;
                let raw = resource.as_raw() as usize;
                Some(Slot { resource, raw, busy: Arc::new(()) })
            })
            .collect::<Option<Vec<_>>>()?;
        let slots: [Slot<ID3D12Resource>; RING_SIZE] = slots.try_into().ok()?;
        *slot = Some(HudlessTextures { size, format: format.0, slots });
    }
    let slots = &slot.as_ref()?.slots;
    // A texture with any live GPU guard or pending/submitted copy is not overwritten.
    let pending = lock(&HUD_PENDING);
    let submitted = lock(&HUD_SUBMITTED);
    if let Some(picked) = pick_free_slot(slots, &pending, &submitted, id) {
        return Some(picked);
    }
    drop((pending, submitted));
    HUD_COUNTS[HUD_BUSY].fetch_add(1, Ordering::Relaxed);
    None
}

/// A host list that recorded copy `id` of the colour without the interface
/// is submitted (in submission order, before the present that follows it).
pub(crate) fn submitted(id: u64) {
    if id == 0 {
        return;
    }
    let mut pending = lock(&HUD_PENDING);
    let mut submitted = lock(&HUD_SUBMITTED);
    mark_submitted(&mut pending, &mut submitted, id);
}

/// At a present of host texture `shown`: it is one the title presents
/// ([`SHOWN`]), and the first copy of it submitted since its last present,
/// if any, is the frame's colour without the interface. Called for every
/// present, frame generation or not: a copy is never left for a later
/// frame's present to take.
pub(crate) fn presented(shown: &ID3D12Resource) -> Option<HudlessCopy> {
    let shown_addr = shown.as_raw() as usize;
    if !SHOWN.iter().any(|s| s.load(Ordering::Relaxed) == shown_addr) {
        SHOWN[SHOWN_NEXT.fetch_add(1, Ordering::Relaxed) as usize % SHOWN.len()].store(shown_addr, Ordering::Relaxed);
    }
    let mut submitted = lock(&HUD_SUBMITTED);
    let first = take_presented(&mut submitted, shown_addr);
    drop(submitted);
    if first.is_some() {
        HUD_COUNTS[HUD_TAGGED].fetch_add(1, Ordering::Relaxed);
    } else if wanted() {
        HUD_COUNTS[HUD_MISSING].fetch_add(1, Ordering::Relaxed);
    }
    // Every ten seconds: where the copies stand.
    static REPORT: Mutex<Option<std::time::Instant>> = Mutex::new(None);
    let mut report = lock(&REPORT);
    let now = std::time::Instant::now();
    if report.is_none_or(|last| now.duration_since(last) >= std::time::Duration::from_secs(10)) {
        *report = Some(now);
        drop(report);
        let take = |n: usize| HUD_COUNTS[n].swap(0, Ordering::Relaxed);
        tracing::debug!(
            copies = take(HUD_COPIES),
            tagged = take(HUD_TAGGED),
            missing = take(HUD_MISSING),
            composites = take(HUD_COMPOSITES),
            again = take(HUD_AGAIN),
            others = take(HUD_OTHERS),
            busy = take(HUD_BUSY),
            "frame generation: hudless copies, last ten seconds"
        );
    }
    first.map(|(texture, busy)| HudlessCopy { texture, _busy: busy })
}

#[cfg(test)]
mod tests {
    use super::*;

    fn test_slots() -> [Slot<usize>; 4] {
        [
            Slot { resource: 100, raw: 100, busy: Arc::new(()) },
            Slot { resource: 200, raw: 200, busy: Arc::new(()) },
            Slot { resource: 300, raw: 300, busy: Arc::new(()) },
            Slot { resource: 400, raw: 400, busy: Arc::new(()) },
        ]
    }

    #[test]
    fn slot_stays_busy_across_presented_and_eviction_while_list_or_copy_guard_lives() {
        let slots = test_slots();
        let mut pending = Vec::new();
        let mut submitted = Vec::new();

        // Fill all 4 slots across 4 frames targeting the same presented surface.
        let mut list_guards = Vec::new();
        for id in 1..=4u64 {
            let (res, busy) = pick_free_slot(&slots, &pending, &submitted, id).unwrap();
            list_guards.push(busy.clone());
            push_pending(&mut pending, CopiedEntry { id, target: 0xABCD, raw: res, resource: res, busy });
            mark_submitted(&mut pending, &mut submitted, id);
        }

        // All 4 slots are busy even before presented() runs.
        assert!(pick_free_slot(&slots, &pending, &submitted, 5).is_none());

        // presented() removes entry 1 (slot 1 => resource 200) and discards entries 2..=4 from `submitted`.
        let (presented_res, presented_guard) = take_presented(&mut submitted, 0xABCD).unwrap();
        assert_eq!(presented_res, 200);
        assert!(submitted.is_empty());

        // Even though `submitted` is empty, all 4 slots remain busy because
        // `list_guards` (title HostLists) and `presented_guard` (dlssfg) are still live.
        assert!(pick_free_slot(&slots, &pending, &submitted, 5).is_none());

        // Dropping the list guard for entry 1 still leaves slot 1 busy because `presented_guard` lives.
        let guard0 = list_guards.remove(0);
        drop(guard0);
        assert!(pick_free_slot(&slots, &pending, &submitted, 5).is_none());

        // Dropping `presented_guard` frees slot 1 (resource 200) for reuse!
        drop(presented_guard);
        let (reused, _reused_guard) = pick_free_slot(&slots, &pending, &submitted, 5).unwrap();
        assert_eq!(reused, 200);

        // Dropping list guard for entry 2 frees slot 2 (resource 300) even though it was evicted by retain().
        drop(list_guards.remove(0));
        let (reused2, _) = pick_free_slot(&slots, &pending, &submitted, 2).unwrap();
        assert_eq!(reused2, 300);
    }

    #[test]
    fn pending_and_submitted_eviction_do_not_free_gpu_busy_slot() {
        let slots = test_slots();
        let mut pending = Vec::new();
        let mut submitted = Vec::new();

        // Slot 1 (id=1 => resource 200) recorded and pruned by id=17 (`id.saturating_sub(c.id) < 16`).
        let (res1, busy1) = pick_free_slot(&slots, &pending, &submitted, 1).unwrap();
        let list_guard1 = busy1.clone();
        push_pending(&mut pending, CopiedEntry { id: 1, target: 0x1, raw: res1, resource: res1, busy: busy1 });

        let (res2, busy2) = pick_free_slot(&slots, &pending, &submitted, 2).unwrap();
        let list_guard2 = busy2.clone();
        push_pending(&mut pending, CopiedEntry { id: 2, target: 0x2, raw: res2, resource: res2, busy: busy2 });

        let (res3, busy3) = pick_free_slot(&slots, &pending, &submitted, 3).unwrap();
        let list_guard3 = busy3.clone();
        push_pending(&mut pending, CopiedEntry { id: 3, target: 0x3, raw: res3, resource: res3, busy: busy3 });

        // Evict id=1 from `pending` by pushing id=17 on the remaining free slot.
        let (res4, busy4) = pick_free_slot(&slots, &pending, &submitted, 17).unwrap();
        let list_guard4 = busy4.clone();
        push_pending(&mut pending, CopiedEntry { id: 17, target: 0x4, raw: res4, resource: res4, busy: busy4 });
        assert!(!pending.iter().any(|c| c.id == 1));

        // Slot 1 is STILL busy because `list_guard1` has not finished/reset.
        assert!(pick_free_slot(&slots, &pending, &submitted, 1).is_none());

        // Move id=2, 3, 17 through submitted and evict id=2 via >= 8 cap (e.g., from earlier resize pool).
        mark_submitted(&mut pending, &mut submitted, 2);
        mark_submitted(&mut pending, &mut submitted, 3);
        mark_submitted(&mut pending, &mut submitted, 17);
        for extra in 20..26u64 {
            push_pending(
                &mut pending,
                CopiedEntry { id: extra, target: 0x99, raw: 999, resource: 999, busy: Arc::new(()) },
            );
            mark_submitted(&mut pending, &mut submitted, extra);
        }
        // id=2 was evicted from `submitted`, yet all 4 slots stay busy while their list guards live.
        assert!(!submitted.iter().any(|c| c.id == 2));
        assert!(pick_free_slot(&slots, &pending, &submitted, 2).is_none());

        drop((list_guard1, list_guard2, list_guard3, list_guard4));
        let (freed, _) = pick_free_slot(&slots, &pending, &submitted, 2).unwrap();
        assert_eq!(freed, res2);
    }

    #[test]
    fn concurrent_slot_allocation_eviction_and_guard_drop_never_reuse_busy_slot() {
        use std::sync::atomic::AtomicUsize;

        struct PoolState {
            slots: [Slot<usize>; 4],
            pending: Vec<CopiedEntry<usize>>,
            submitted: Vec<CopiedEntry<usize>>,
        }

        // Drops `active` count before dropping `_busy` so any observer seeing
        // `Arc::strong_count(&slot.busy) == 1` is guaranteed `active == 0`.
        struct GpuHold {
            active: Arc<AtomicUsize>,
            _busy: Arc<()>,
        }

        impl Drop for GpuHold {
            fn drop(&mut self) {
                self.active.fetch_sub(1, Ordering::AcqRel);
            }
        }

        let slot_active: [Arc<AtomicUsize>; 4] = std::array::from_fn(|_| Arc::new(AtomicUsize::new(0)));
        let pool = Arc::new(Mutex::new(PoolState {
            slots: test_slots(),
            pending: Vec::new(),
            submitted: Vec::new(),
        }));
        let next_id = Arc::new(AtomicU64::new(1));
        let (tx_sub, rx_sub) = std::sync::mpsc::channel::<u64>();
        let (tx_gpu, rx_gpu) = std::sync::mpsc::channel::<GpuHold>();

        // GPU completion thread simulating asynchronous HostList/dlssfg fence completion.
        let gpu_reaper = std::thread::spawn(move || {
            let mut held = Vec::new();
            while let Ok(item) = rx_gpu.recv() {
                held.push(item);
                if held.len() >= 3 {
                    held.remove(0);
                }
            }
        });

        // Submitter thread moving pending -> submitted (exercising >= 8 eviction).
        let pool_sub = pool.clone();
        let submitter = std::thread::spawn(move || {
            while let Ok(id) = rx_sub.recv() {
                let mut p = lock(&pool_sub);
                let PoolState { pending, submitted, .. } = &mut *p;
                mark_submitted(pending, submitted, id);
            }
        });

        // Presenter thread taking presented copies and holding HudlessCopy guards out of order.
        let pool_pres = pool.clone();
        let slot_active_pres = slot_active.clone();
        let stop_pres = Arc::new(AtomicBool::new(false));
        let stop_pres_w = stop_pres.clone();
        let presenter = std::thread::spawn(move || {
            let mut copy_guards: Vec<GpuHold> = Vec::new();
            while !stop_pres_w.load(Ordering::Acquire) {
                let taken = {
                    let mut p = lock(&pool_pres);
                    take_presented(&mut p.submitted, 0xABCD)
                };
                if let Some((res, busy)) = taken {
                    let idx = (res / 100) - 1;
                    slot_active_pres[idx].fetch_add(1, Ordering::AcqRel);
                    copy_guards.push(GpuHold {
                        active: slot_active_pres[idx].clone(),
                        _busy: busy,
                    });
                    if copy_guards.len() > 2 {
                        copy_guards.remove(0);
                    }
                }
                std::thread::yield_now();
            }
        });

        // Two recording threads exhausting the 4-slot pool concurrently.
        let mut recorders = Vec::new();
        for t in 0..2 {
            let pool_r = pool.clone();
            let id_r = next_id.clone();
            let slot_active_r = slot_active.clone();
            let tx_sub_r = tx_sub.clone();
            let tx_gpu_r = tx_gpu.clone();
            recorders.push(std::thread::spawn(move || {
                for i in 0..200 {
                    let id = id_r.fetch_add(1, Ordering::Relaxed);
                    let picked = {
                        let mut p = lock(&pool_r);
                        let PoolState { slots, pending, submitted } = &mut *p;
                        if let Some((res, busy)) = pick_free_slot(slots, pending, submitted, id) {
                            let idx = (res / 100) - 1;
                            assert_eq!(
                                slot_active_r[idx].load(Ordering::Acquire),
                                0,
                                "slot {idx} picked while still GPU-busy"
                            );
                            slot_active_r[idx].fetch_add(1, Ordering::AcqRel);
                            let list_guard = GpuHold {
                                active: slot_active_r[idx].clone(),
                                _busy: busy.clone(),
                            };
                            push_pending(
                                pending,
                                CopiedEntry {
                                    id,
                                    target: if (t + i) % 5 == 0 { 0xBEEF } else { 0xABCD },
                                    raw: res,
                                    resource: res,
                                    busy,
                                },
                            );
                            Some(list_guard)
                        } else {
                            None
                        }
                    };
                    if let Some(list_guard) = picked {
                        let _ = tx_gpu_r.send(list_guard);
                        let _ = tx_sub_r.send(id);
                    }
                    if i % 7 == 0 {
                        std::thread::yield_now();
                    }
                }
            }));
        }

        for r in recorders {
            r.join().expect("recorder finished");
        }
        drop(tx_sub);
        submitter.join().expect("submitter finished");
        stop_pres.store(true, Ordering::Release);
        presenter.join().expect("presenter finished");
        drop(tx_gpu);
        gpu_reaper.join().expect("gpu reaper finished");

        let mut p = lock(&pool);
        p.pending.clear();
        p.submitted.clear();
        for idx in 0..4 {
            assert_eq!(slot_active[idx].load(Ordering::Acquire), 0);
            assert_eq!(Arc::strong_count(&p.slots[idx].busy), 1);
        }
    }

    #[test]
    fn ring_size_twelve_serves_deep_mfg_queue_with_ten_busy_slots() {
        let slots: [Slot<usize>; RING_SIZE] = std::array::from_fn(|i| Slot {
            resource: (i + 1) * 100,
            raw: (i + 1) * 100,
            busy: Arc::new(()),
        });
        let held: Vec<Arc<()>> = slots[..10].iter().map(|s| s.busy.clone()).collect();
        let (picked, _guard) = pick_free_slot(&slots, &[], &[], 0).expect("free slot beyond 10 busy slots");
        assert_eq!(picked, 1100);
        drop(held);
    }
}

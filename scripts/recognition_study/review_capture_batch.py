#!/usr/bin/env python3
"""Private whole-chord review collection; never a corpus promotion command.

No network, recognition API, training, or production writes. JSON attestations
record what reviewers declare; they cannot establish real human independence.
"""
from __future__ import annotations

import argparse
from datetime import datetime, timedelta, timezone
import hashlib
import html
import json
import os
from pathlib import Path, PurePosixPath
import shutil
import sys
import tempfile

import fetch_capture_export as fetch
import stage_capture_export as staging

SOURCE_ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(SOURCE_ROOT / "recognition_ml"))
from ichart_recognition_ml.chord_notation import (  # noqa: E402
    CanonicalChordLabelError, require_canonical_chord_label,
)
from ichart_recognition_ml.study_import import decode_canonical_study_packet  # noqa: E402
from ichart_recognition_ml.research.blind_ink_tool import _display_geometry  # noqa: E402
from ichart_recognition_ml.errors import ContractError  # noqa: E402

REVIEW_VERSION = "recognition-study-whole-chord-review-v1"
JOB_VERSION = "recognition-study-whole-chord-job-v1"
MERGE_VERSION = "recognition-study-whole-chord-evidence-v1"
MAX_REVIEW_BYTES = 1024 * 1024
OUTCOMES = ("not-collected", "canonical-notation", "human-ambiguous", "no-read", "technical-failure")
NOTATION_KEY = (("C7", "dominant seventh"), ("C-7", "minor seventh"),
                ("C△7", "major seventh"), ("Cø7", "half-diminished seventh"),
                ("C7/G", "slash bass"))
EXTERNAL_GATES = ["fresh_authoritative_consent_reconciliation", "protected_writer_split_registry_verification",
                  "collection_and_pipeline_provenance", "reviewed_corpus_adapter", "complete_three_role_corpus"]


class ReviewError(ValueError):
    """Fixed error codes only: safe to print without handwriting or identifiers."""


def need(condition, code):
    if not condition:
        raise ReviewError(code)


def exact(value, fields, code):
    need(isinstance(value, dict) and set(value) == set(fields.split()), code)


def digest(value):
    need(isinstance(value, str) and staging.SHA.fullmatch(value) is not None, "invalid_digest")
    return value


def read_private(path, maximum):
    path = Path(os.path.abspath(Path(path).expanduser()))
    try:
        fetch._no_symlinks(path)
        need(path.is_file() and path.stat().st_size <= maximum, "private_file_missing_or_oversized")
        with path.open("rb") as handle:
            data = handle.read(maximum + 1)
        need(len(data) <= maximum, "private_file_oversized")
        return data
    except fetch.FetchError:
        raise ReviewError("symlink_input_forbidden") from None


def timestamp(value, now):
    need(isinstance(value, str) and len(value) <= 64, "invalid_review_timestamp")
    try:
        result = datetime.fromisoformat(value.replace("Z", "+00:00"))
    except ValueError:
        raise ReviewError("invalid_review_timestamp") from None
    need(result.tzinfo is not None and result.utcoffset() == timedelta(0), "review_timestamp_requires_utc")
    need(result <= now + timedelta(minutes=5), "future_review_timestamp")
    return result


def _json(data):
    try:
        return staging.parse_json(data)
    except staging.StagingError:
        raise ReviewError("invalid_review_json") from None


def verify_batch(batch_dir, export_path, expected_manifest_sha256, expected_capture_set_sha256):
    """Recompute exact historical staging bindings, not continuing consent.

    The supplied manifest digest must come from a trusted fetch receipt. The
    original export is revalidated at its ORIGINAL snapshot time. A newer
    consent snapshot must be reconciled separately without rewriting reviews.
    """
    batch = Path(os.path.abspath(Path(batch_dir).expanduser()))
    manifest_bytes = read_private(batch / "manifest.json", MAX_REVIEW_BYTES)
    need(staging.sha(manifest_bytes) == digest(expected_manifest_sha256), "staging_manifest_hash_mismatch")
    manifest = _json(manifest_bytes)
    exact(manifest, "schema_version input_export_sha256 record_count input_row_count writer_count authorization_snapshot_at consent_event_watermark eligibility split_manifest ground_truth_frozen provenance promotion_requirement files", "invalid_staging_manifest")
    need(manifest["schema_version"] == staging.VERSION and manifest["eligibility"] == staging.ELIGIBILITY
         and manifest["ground_truth_frozen"] is False and manifest["split_manifest"] is None,
         "staging_not_review_only")
    files = manifest["files"]
    need(isinstance(files, dict) and 3 <= len(files) <= 13, "invalid_staging_file_list")
    cached, total = {}, 0
    for name, binding in files.items():
        need(isinstance(name, str) and "\\" not in name, "unsafe_staging_path")
        parts = PurePosixPath(name)
        need(not parts.is_absolute() and all(p not in (".", "..") for p in parts.parts)
             and parts.as_posix() == name, "unsafe_staging_path")
        exact(binding, "sha256 byte_count", "invalid_staging_file_binding")
        need(type(binding["byte_count"]) is int and 0 <= binding["byte_count"] <= staging.MAX_FILE,
             "invalid_staging_byte_count")
        value = read_private(batch / name, min(binding["byte_count"], staging.MAX_FILE))
        need(len(value) == binding["byte_count"] and staging.sha(value) == digest(binding["sha256"]),
             "staging_file_hash_mismatch")
        total += len(value)
        need(total <= staging.MAX_FILE, "staging_byte_budget_exceeded")
        cached[name] = value
    actual = set()
    for path in batch.rglob("*"):
        need(not path.is_symlink(), "symlink_input_forbidden")
        if path.is_file():
            actual.add(path.relative_to(batch).as_posix())
    need(actual == set(files) | {"manifest.json"}, "staging_extra_or_missing_files")
    export = read_private(export_path, staging.MAX_FILE)
    need(staging.sha(export) == digest(manifest["input_export_sha256"]), "source_export_hash_mismatch")
    lines = export.splitlines()
    need(1 <= len(lines) <= 10, "outside_first10_review_scope")
    records, packets, seen = [], {}, {}
    snapshot = (manifest["authorization_snapshot_at"], manifest["consent_event_watermark"])
    try:
        original_time = staging.time_value(snapshot[0])
        for line in lines:
            need(0 < len(line) <= staging.MAX_LINE, "source_row_byte_budget_exceeded")
            row = staging.parse_json(line)
            need((row["exported_at"], row["consent_event_watermark"]) == snapshot, "mixed_source_snapshots")
            record, packet = staging.validate_row(row, original_time)
            capture = record["capture_id"]
            if capture in seen:
                need(seen[capture] == record["source_row_sha256"], "duplicate_source_capture_mismatch")
                continue
            seen[capture] = record["source_row_sha256"]
            records.append(record)
            packets[record["canonical_packet_file"]] = packet
    except (staging.StagingError, KeyError, TypeError, ValueError, ContractError):
        raise ReviewError("historical_source_binding_invalid") from None
    records.sort(key=lambda r: r["capture_id"])
    blank = [dict(capture_id=r["capture_id"], source_row_sha256=r["source_row_sha256"],
                  writer_id_hash=r["writer_id_hash"], observed_label=None, writer_confirmation=None,
                  reader_annotations=[], adjudication=None, review_status="pending-human-review",
                  eligibility=dict(staging.ELIGIBILITY)) for r in records]
    expected = dict(packets)
    expected["records.jsonl"] = b"".join(staging.json_bytes(r) + b"\n" for r in records)
    expected["review-template.jsonl"] = b"".join(staging.json_bytes(r) + b"\n" for r in blank)
    expected[".gitignore"] = b"*\n!.gitignore\n"
    need(cached == expected, "staging_source_or_template_mismatch")
    need(all(type(manifest[k]) is int for k in ("record_count", "input_row_count", "writer_count"))
         and manifest["record_count"] == len(records) and manifest["input_row_count"] == len(lines)
         and manifest["writer_count"] == len({r["writer_id_hash"] for r in records}) == 1,
         "staging_count_or_writer_mismatch")
    keys = ("capture_id", "canonical_packet_sha256", "envelope_sha256", "signed_grant_sha256")
    capture_set = staging.sha(staging.json_bytes([{k: r[k] for k in keys} for r in records]))
    need(capture_set == digest(expected_capture_set_sha256), "capture_set_hash_mismatch")
    return records, packets, manifest


def job_bindings(records, manifest_sha, capture_set_sha):
    return dict(schema_version=JOB_VERSION, batch_manifest_sha256=manifest_sha,
                capture_set_sha256=capture_set_sha,
                cards=[dict(review_id=staging.sha((r["capture_id"] + ":" + r["source_row_sha256"]).encode()),
                            source_row_sha256=r["source_row_sha256"], packet_sha256=r["canonical_packet_sha256"])
                       for r in records])


def _publish(output_dir, files, windows_acl_reviewed):
    try:
        output = fetch.validate_destination(output_dir, SOURCE_ROOT, windows_acl_reviewed)
    except fetch.FetchError as error:
        raise ReviewError(str(error)) from None
    temporary = Path(tempfile.mkdtemp(prefix=".whole-chord-review-", dir=output.parent))
    try:
        if os.name != "nt":
            temporary.chmod(0o700)
        for name, data in files.items():
            target = temporary / name
            with target.open("xb") as handle:
                handle.write(data)
            if os.name != "nt":
                target.chmod(0o600)
        output.mkdir(mode=0o700)
        # A receipt is the completion marker, published after all other files.
        for item in sorted(temporary.iterdir(), key=lambda p: (p.name.endswith("receipt.json"), p.name)):
            item.rename(output / item.name)
    finally:
        shutil.rmtree(temporary)


_FORM_SCRIPT = r"""
'use strict';
const payload = PAYLOAD;
const $ = id => document.getElementById(id);
const rows = [];
const data = payload.cards.map(c => ({review_id:c.review_id,source_row_sha256:c.source_row_sha256,
 packet_sha256:c.packet_sha256,outcome:'not-collected',canonical_label:null,
 own_handwriting:null,prompt_matches:null,recorded_at:null}));
function text(tag,value) { const e=document.createElement(tag);e.textContent=value;return e; }
function choice(options) { const e=document.createElement('select');
 options.forEach(([value,label])=>{const o=text('option',label);o.value=value;e.append(o);});return e; }
function check(label) {const wrap=document.createElement('label'),input=document.createElement('input');
 input.type='checkbox';wrap.append(input,document.createTextNode(' '+label));return {wrap,input};}
payload.cards.forEach((card,i)=>{
 const panel=document.createElement('section');panel.append(text('h2','Card '+(i+1)));
 const svg=document.createElementNS('http://www.w3.org/2000/svg','svg');svg.setAttribute('viewBox','0 0 800 420');
 svg.setAttribute('role','img');svg.setAttribute('aria-label','Captured handwriting for card '+(i+1));
 card.geometry.forEach(p=>{const path=document.createElementNS(svg.namespaceURI,'path');
 path.setAttribute('d',p.path);path.setAttribute('fill','none');path.setAttribute('stroke','#111');
 path.setAttribute('stroke-width','3');path.setAttribute('stroke-linecap','round');path.setAttribute('stroke-linejoin','round');svg.append(path);});
 panel.append(svg);
 if(payload.role==='writer') panel.append(text('p','Displayed instruction: '+card.display_text));
 const outcome=choice([['not-collected','Not reviewed yet'],['canonical-notation','Chord notation'],
 ['human-ambiguous','Ambiguous / cannot read confidently'],['no-read','No readable notation (not a training negative)'],
 ['technical-failure','Technical failure / cannot inspect']]);
 const label=document.createElement('input');label.type='text';label.maxLength=64;label.autocomplete='off';
 label.placeholder='Full canonical chord label';label.setAttribute('aria-label','Whole chord label for card '+(i+1));
 panel.append(text('label',payload.role==='writer'?'What chord did you intend to write?':'Read the complete visible chord.'),outcome,label);
 const own=payload.role==='writer'?check('This is my own handwriting'):null;
 const match=payload.role==='writer'?check('I checked the ink and it matches the displayed instruction'):null;
 if(own)panel.append(own.wrap,match.wrap);
 const status=text('p','Not saved in this review.'),save=text('button','Save this card in review');save.type='button';
 function changed(){data[i].outcome='not-collected';data[i].canonical_label=null;data[i].recorded_at=null;
 data[i].own_handwriting=null;data[i].prompt_matches=null;status.textContent='Changed; save this card again before exporting.';}
 [outcome,label,own?.input,match?.input].filter(Boolean).forEach(e=>e.addEventListener('input',changed));
 save.onclick=()=>{if(outcome.value==='canonical-notation'&&!label.value.trim()) {status.textContent='Enter a whole chord label.';return;}
 data[i]={review_id:card.review_id,source_row_sha256:card.source_row_sha256,packet_sha256:card.packet_sha256,
 outcome:outcome.value,canonical_label:outcome.value==='canonical-notation'?label.value.trim():null,
 own_handwriting:outcome.value==='not-collected'?null:own?own.input.checked:null,
 prompt_matches:outcome.value==='not-collected'?null:match?match.input.checked:null,
 recorded_at:outcome.value==='not-collected'?null:new Date().toISOString()};
 status.textContent=outcome.value==='not-collected'?'Kept as not reviewed.':'Saved in this page; export the review file to keep it.';};
 panel.append(save,status);$('cards').append(panel);rows.push(panel);
});
$('export').onclick=()=>{
 const id=$('actor').value.trim();if(!/^[0-9a-f]{64}$/.test(id)){ $('status').textContent='Enter the stable 64-character lowercase reviewer ID supplied by the coordinator.';return; }
 if(!$('private-storage').checked){$('status').textContent='First confirm this browser will let you save inside the protected private review folder. Configure Ask where to save each file; do not use an unverified default Downloads folder.';return;}
 if(!$('human').checked||!$('role-attestation').checked||(payload.role!=='writer'&&!$('music').checked)){
 $('status').textContent='Complete the actual reviewer declarations first. Do not declare a review performed by someone else.';return;}
 const now=new Date().toISOString();
 const participant=payload.role==='writer'?{handedness:$('handedness').value||null,pencil_experience:$('experience').value||null,
 source:'participant-self-report',recorded_at:now}:null;
 const doc={schema_version:payload.review_version,review_job_sha256:payload.job_sha256,role:payload.role,
 actor:{id_hash:id,is_human:true,music_literate:payload.role==='writer'?$('music').checked:true,
 blind:payload.role!=='writer',is_capture_writer:payload.role==='writer',source:'local-person-entry',recorded_at:now},
 participant,cards:data};
 const bytes=JSON.stringify(doc,null,2)+'\n';const blob=new Blob([bytes],{type:'application/json'});
 const url=URL.createObjectURL(blob),a=document.createElement('a');a.href=url;a.download='whole-chord-'+payload.role+'-review.json';a.click();
 setTimeout(()=>URL.revokeObjectURL(url),1000);$('status').textContent='Review download requested. Choose the same ACL-protected private review folder. If the browser cannot ask for that location, cancel the download. Give the private file to the coordinator for validation. Training remains disabled.';
};
window.addEventListener('beforeunload',event=>{event.preventDefault();event.returnValue='Export your review before leaving.';});
"""


def _page(role, job, records, packets):
    cards = []
    for binding, record in zip(job["cards"], records):
        try:
            strokes = decode_canonical_study_packet(packets[record["canonical_packet_file"]])
        except ContractError:
            raise ReviewError("packet_decode_failed") from None
        # The shared decoder retains exact source bytes; geometry is display-only.
        geometry = _display_geometry(strokes) if any(s.points for s in strokes) else []
        card = dict(binding, geometry=geometry)
        if role == "writer":
            card["display_text"] = record["prompted_intent"]["displayText"]
        cards.append(card)
    payload = dict(role=role, review_version=REVIEW_VERSION,
                   job_sha256=staging.sha(staging.json_bytes(job)), cards=cards)
    encoded = json.dumps(payload, ensure_ascii=False, separators=(",", ":")).replace("<", "\\u003c").replace(">", "\\u003e").replace("&", "\\u0026")
    script = _FORM_SCRIPT.replace("PAYLOAD", encoded)
    # Reader script contains no writer-only data or participant values. The
    # generic branch names are not answers and cannot reveal absent values.
    import base64
    script_hash = base64.b64encode(hashlib.sha256(script.encode()).digest()).decode()
    writer = role == "writer"
    title = "Confirm your handwriting" if writer else "Read the whole handwritten chord"
    notation_key = "; ".join("<code>" + html.escape(label) + "</code> (" + html.escape(meaning) + ")"
                             for label, meaning in NOTATION_KEY)
    instruction = ("Inspect each card, enter the chord you intended, and confirm authorship and whether the ink matches its displayed instruction. Save each card, then export your review."
                   if writer else "Use the ink alone. Enter the complete visible chord, or record uncertainty or a technical failure. Work independently without another review or an expected answer. Save each card, then export your review.")
    attestation = "I am the person who wrote these cards" if writer else "I reviewed independently without seeing expected answers or another person's transcriptions"
    participant = ('<fieldset><legend>Participant facts</legend><label>Writing hand <select id="handedness"><option value="">Not supplied</option><option value="left">Left</option><option value="right">Right</option></select></label>'
                   '<label>Apple Pencil experience <select id="experience"><option value="">Not supplied</option><option value="novice">Novice</option><option value="experienced">Experienced</option></select></label></fieldset>') if writer else ""
    actor_control = (f'<p>This form is bound to the writer of these captures. Confirm below that you wrote them.</p>'
                     f'<input type="hidden" id="actor" readonly value="{records[0]["writer_id_hash"]}">'
                     if writer else
                     '<label for="actor">Your stable reviewer ID (64 lowercase hexadecimal characters, supplied by the coordinator)</label>'
                     '<input type="text" id="actor" maxlength="64" autocomplete="off">')
    page = f'''<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; script-src 'sha256-{script_hash}'; style-src 'unsafe-inline'; connect-src 'none'; img-src 'none'; base-uri 'none'; form-action 'none'">
<title>{html.escape(title)}</title><style>*{{box-sizing:border-box}}body{{font:17px system-ui;margin:0;background:#f1f4f7;color:#17202a}}main{{max-width:920px;margin:auto;padding:20px}}h1{{font-size:1.65rem}}p{{line-height:1.5}}section,fieldset{{margin:20px 0;padding:18px;background:white;border:1px solid #bac5ce;border-radius:12px}}svg{{width:100%;height:auto;max-height:420px;background:white;border:1px solid #d4dbe1}}label{{display:block;margin:14px 0 8px}}input[type=text],select{{font:inherit;max-width:100%;width:100%;padding:10px;margin:8px 0;border:1px solid #8394a2;border-radius:6px}}input[type=checkbox]{{width:22px;height:22px;vertical-align:middle}}button{{font:inherit;padding:12px 16px;min-height:46px;background:#0864a8;color:white;border:0;border-radius:7px;margin:12px 0}}.note{{color:#445766}}#status{{min-height:3em}}code{{overflow-wrap:anywhere}}</style></head><body><main>
<h1>{html.escape(title)}</h1><p>{html.escape(instruction)}</p>
<p class="note">Notation key: {notation_key}. Use these spellings for the chord you actually read or intended. The shortcuts <code>Cm7</code> and <code>Cmaj7</code> are not accepted; use <code>C-7</code> and <code>C△7</code>. Do not guess or change the chord to match an expected answer.</p>
<p class="note">Private local review. Nothing is sent over the network. Answers are not saved until you export the review file. This page does not make a training example or verify reviewer identity.</p>
{actor_control}
<label><input type="checkbox" id="human"> I am a human recording my own review</label>
<label><input type="checkbox" id="music"> I can read chord notation</label>
<label><input type="checkbox" id="role-attestation"> {html.escape(attestation)}</label>{participant}
<div id="cards"></div><h2>Save privately</h2><p>Before exporting, set your browser to ask where to save each file. Choose the same ACL-protected private review folder used by the coordinator. An ordinary Downloads, Documents, Desktop or cloud folder is not assumed private.</p>
<label><input type="checkbox" id="private-storage"> I can choose the protected private review folder for this export</label>
<button id="export" type="button">Export review file</button><p id="status" role="status" aria-live="polite"></p>
<p class="note">Use canonical chord notation. Uncertain notation stays unresolved; it is not automatically a negative training example. The coordinator validates exported files separately.</p>
</main><script>{script}</script></body></html>'''
    return page.encode()


def prepare(batch_dir, export_path, manifest_sha, capture_set_sha, output_dir, *, windows_acl_reviewed=False):
    batch, output = Path(batch_dir).absolute(), Path(output_dir).absolute()
    need(batch != output and batch not in output.parents, "output_overlaps_immutable_batch")
    records, packets, manifest = verify_batch(batch_dir, export_path, manifest_sha, capture_set_sha)
    job = job_bindings(records, manifest_sha, capture_set_sha)
    files = {"review-job.json": staging.json_bytes(job) + b"\n", ".gitignore": b"*\n!.gitignore\n"}
    for name, role in (("writer.html", "writer"), ("reader-a.html", "reader"),
                       ("reader-b.html", "reader"), ("adjudicator.html", "adjudicator")):
        files[name] = _page(role, job, records, packets)
    receipt = dict(schema_version=JOB_VERSION, record_count=len(records), writer_count=1,
                   review_job_sha256=staging.sha(staging.json_bytes(job)),
                   batch_manifest_sha256=manifest_sha, capture_set_sha256=capture_set_sha,
                   authorization_snapshot_at=manifest["authorization_snapshot_at"],
                   authorization_is_historical_snapshot=True, eligibility=dict(staging.ELIGIBILITY),
                   files={name: dict(sha256=staging.sha(value), byte_count=len(value)) for name, value in files.items()})
    files["prepare-receipt.json"] = staging.json_bytes(receipt) + b"\n"
    _publish(output_dir, files, windows_acl_reviewed)
    return receipt


def validate_sidecar(data, job, records, now):
    value = _json(data)
    exact(value, "schema_version review_job_sha256 role actor participant cards", "invalid_review_fields")
    need(value["schema_version"] == REVIEW_VERSION and value["review_job_sha256"] == staging.sha(staging.json_bytes(job)),
         "review_job_binding_mismatch")
    role = value["role"]
    need(role in ("writer", "reader", "adjudicator"), "invalid_review_role")
    actor = value["actor"]
    exact(actor, "id_hash is_human music_literate blind is_capture_writer source recorded_at", "invalid_actor_fields")
    identity = digest(actor["id_hash"])
    need(actor["is_human"] is True and type(actor["music_literate"]) is bool
         and actor["source"] == "local-person-entry", "human_review_attestation_required")
    writer_hash = records[0]["writer_id_hash"]
    if role == "writer":
        need(identity == writer_hash and actor["is_capture_writer"] is True and actor["blind"] is False,
             "writer_identity_or_role_mismatch")
    else:
        need(identity != writer_hash and actor["is_capture_writer"] is False
             and actor["music_literate"] is True and actor["blind"] is True, "independent_reader_attestation_required")
    actor_time = timestamp(actor["recorded_at"], now)
    snapshot = staging.time_value(records[0]["authorization_snapshot_at"])
    need(actor_time >= snapshot, "review_predates_source_snapshot")
    participant = value["participant"]
    if role == "writer":
        exact(participant, "handedness pencil_experience source recorded_at", "invalid_participant_fields")
        need(participant["handedness"] in (None, "left", "right")
             and participant["pencil_experience"] in (None, "novice", "experienced")
             and participant["source"] == "participant-self-report", "invalid_participant_provenance")
        need(snapshot <= timestamp(participant["recorded_at"], now) <= actor_time, "invalid_participant_timestamp_order")
    else:
        need(participant is None, "reader_must_not_carry_participant_facts")
    cards = value["cards"]
    need(isinstance(cards, list) and len(cards) == len(job["cards"]), "missing_or_extra_review_cards")
    expected = {c["review_id"]: c for c in job["cards"]}
    seen = set()
    for card in cards:
        exact(card, "review_id source_row_sha256 packet_sha256 outcome canonical_label own_handwriting prompt_matches recorded_at", "invalid_card_review_fields")
        key = card["review_id"]
        need(isinstance(key, str) and key in expected and key not in seen, "duplicate_or_unknown_review_card")
        seen.add(key)
        need(all(card[k] == expected[key][k] for k in ("source_row_sha256", "packet_sha256")), "review_source_binding_mismatch")
        outcome = card["outcome"]
        need(outcome in OUTCOMES, "invalid_review_outcome")
        if outcome == "canonical-notation":
            label = card["canonical_label"]
            need(isinstance(label, str) and 1 <= len(label) <= 64, "invalid_canonical_chord_label")
            try:
                require_canonical_chord_label(label)
            except CanonicalChordLabelError:
                raise ReviewError("invalid_canonical_chord_label") from None
        else:
            need(card["canonical_label"] is None, "noncanonical_outcome_has_label")
        if outcome == "not-collected":
            need(all(card[k] is None for k in ("own_handwriting", "prompt_matches", "recorded_at")), "uncollected_card_claims_evidence")
        else:
            need(snapshot <= timestamp(card["recorded_at"], now) <= actor_time, "invalid_card_timestamp_order")
            if role == "writer":
                need(type(card["own_handwriting"]) is bool and type(card["prompt_matches"]) is bool, "writer_card_confirmation_missing")
            else:
                need(card["own_handwriting"] is None and card["prompt_matches"] is None, "reader_claims_writer_confirmation")
    return value


def merge_reviews(batch_dir, export_path, manifest_sha, capture_set_sha, review_paths, output_dir=None, *, windows_acl_reviewed=False, now=None):
    now = now or datetime.now(timezone.utc)
    records, _, _ = verify_batch(batch_dir, export_path, manifest_sha, capture_set_sha)
    if output_dir is not None:
        batch, output = Path(batch_dir).absolute(), Path(output_dir).absolute()
        need(batch != output and batch not in output.parents, "output_overlaps_immutable_batch")
    job = job_bindings(records, manifest_sha, capture_set_sha)
    need(len(review_paths) <= 4, "too_many_review_files")
    reviews, identities, review_hashes = [], set(), []
    for path in review_paths:
        review_bytes = read_private(path, MAX_REVIEW_BYTES)
        review = validate_sidecar(review_bytes, job, records, now)
        need(review["actor"]["id_hash"] not in identities, "review_actor_not_distinct")
        identities.add(review["actor"]["id_hash"])
        reviews.append(review)
        review_hashes.append(staging.sha(review_bytes))
    groups = {role: [r for r in reviews if r["role"] == role] for role in ("writer", "reader", "adjudicator")}
    need(len(groups["writer"]) <= 1 and len(groups["reader"]) <= 2 and len(groups["adjudicator"]) <= 1,
         "duplicate_review_role")
    lookup = [{c["review_id"]: c for c in r["cards"]} for r in reviews]
    merged = []
    for binding, record in zip(job["cards"], records):
        evidence = {role: [] for role in groups}
        for review, cards in zip(reviews, lookup):
            evidence[review["role"]].append(dict(actor=review["actor"], card=cards[binding["review_id"]],
                                                  participant=review["participant"]))
        writer = evidence["writer"][0] if evidence["writer"] else None
        readers = evidence["reader"]
        adjudicator = evidence["adjudicator"][0] if evidence["adjudicator"] else None
        blockers, resolution, result = [], "pending", None
        if not writer or writer["card"]["outcome"] == "not-collected":
            blockers.append("writer_confirmation_missing")
        elif not writer["card"]["own_handwriting"] or not writer["card"]["prompt_matches"]:
            blockers.append("writer_ownership_or_prompt_match_not_confirmed")
        if not writer or any(writer["participant"][k] is None for k in ("handedness", "pencil_experience")):
            blockers.append("participant_facts_missing")
        if len(readers) != 2 or any(r["card"]["outcome"] == "not-collected" for r in readers):
            blockers.append("two_reader_transcriptions_missing")
        else:
            answers = [(r["card"]["outcome"], r["card"]["canonical_label"]) for r in readers]
            if answers[0] == answers[1]:
                resolution, result = "readers-agreed", answers[0]
            elif adjudicator and adjudicator["card"]["outcome"] != "not-collected":
                resolution = "independently-adjudicated"
                result = (adjudicator["card"]["outcome"], adjudicator["card"]["canonical_label"])
            else:
                blockers.append("distinct_adjudication_missing")
        if result is not None:
            if result[0] != "canonical-notation":
                blockers.append("ambiguous_negative_or_failure_excluded_from_notation_supervision")
            elif writer and (writer["card"]["outcome"], writer["card"]["canonical_label"]) != result:
                blockers.append("writer_intent_and_visible_label_differ")
            if result[0] == "canonical-notation" and record["prompted_intent"]["displayText"] != result[1]:
                blockers.append("prompt_and_visible_label_require_reviewed_mapping_or_execution_error")
        merged.append(dict(schema_version=MERGE_VERSION, capture_id=record["capture_id"], **binding,
                           writer_id_hash=record["writer_id_hash"], evidence=evidence,
                           declared_resolution=resolution, declared_visible_result=list(result) if result is not None else None,
                           review_evidence_complete=not blockers, review_blockers=blockers,
                           ground_truth_frozen=False, split_assignment=None, eligibility=dict(staging.ELIGIBILITY)))
    writer_cards = [row["evidence"]["writer"][0]["card"] for row in merged if row["evidence"]["writer"]]
    participant_complete = bool(groups["writer"] and all(
        groups["writer"][0]["participant"][key] is not None for key in ("handedness", "pencil_experience")))
    receipt = dict(schema_version=MERGE_VERSION, record_count=len(records), review_file_count=len(reviews),
                   declared_writer_reviewed_count=sum(c["outcome"] != "not-collected" for c in writer_cards),
                   declared_writer_prompt_confirmed_count=sum(
                       c["outcome"] == "canonical-notation" and c["own_handwriting"] is True
                       and c["prompt_matches"] is True for c in writer_cards),
                   participant_facts_complete=participant_complete,
                   declared_complete_review_count=sum(r["review_evidence_complete"] for r in merged),
                   pending_review_count=sum(not r["review_evidence_complete"] for r in merged),
                   reviewer_attestations_independently_verified=False,
                   batch_manifest_sha256=manifest_sha, capture_set_sha256=capture_set_sha,
                   review_job_sha256=staging.sha(staging.json_bytes(job)),
                   external_blockers=list(EXTERNAL_GATES), training_ready=False,
                   eligibility=dict(staging.ELIGIBILITY))
    if output_dir is not None:
        payload = b"".join(staging.json_bytes(row) + b"\n" for row in merged)
        receipt["merged_evidence_sha256"] = staging.sha(payload)
        receipt["review_input_sha256"] = sorted(review_hashes)
        _publish(output_dir, {"merged-evidence.jsonl": payload,
                             "review-receipt.json": staging.json_bytes(receipt) + b"\n",
                             ".gitignore": b"*\n!.gitignore\n"}, windows_acl_reviewed)
    return receipt


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    actions = parser.add_subparsers(dest="action", required=True)
    for name in ("prepare", "validate", "merge"):
        command = actions.add_parser(name)
        command.add_argument("--batch-dir", required=True, type=Path)
        command.add_argument("--export-jsonl", required=True, type=Path)
        command.add_argument("--expected-manifest-sha256", required=True)
        command.add_argument("--expected-capture-set-sha256", required=True)
        command.add_argument("--acknowledge-private-windows-acl", action="store_true")
        if name != "validate":
            command.add_argument("--output-dir", required=True, type=Path)
        if name != "prepare":
            command.add_argument("--review", type=Path, action="append", default=[])
    args = parser.parse_args(argv)
    common = (args.batch_dir, args.export_jsonl, args.expected_manifest_sha256, args.expected_capture_set_sha256)
    try:
        if args.action == "prepare":
            receipt = prepare(*common, args.output_dir, windows_acl_reviewed=args.acknowledge_private_windows_acl)
        else:
            receipt = merge_reviews(*common, args.review, getattr(args, "output_dir", None),
                                    windows_acl_reviewed=args.acknowledge_private_windows_acl)
        # Aggregate metadata only; never print review answers or source identities.
        print(json.dumps({k: v for k, v in receipt.items() if k != "files"}, sort_keys=True))
        return 0
    except (ReviewError, staging.StagingError, fetch.FetchError) as error:
        print(json.dumps({"ok": False, "error": str(error)}, sort_keys=True), file=sys.stderr)
        return 2
    except (OSError, UnicodeError, TypeError, KeyError, ValueError, ContractError):
        print('{"error":"private_review_io_or_shape_error","ok":false}', file=sys.stderr)
        return 2


if __name__ == "__main__":
    raise SystemExit(main())

# Tailscode ColdRead

The quality and latency gate for composer predictions: a warm small model cold-reads
the next message from settled turns, and the gate checks whether the ghost speaks when
intent continues, keeps quiet when the task is done, stays in one line and in the user's
language, avoids echoing the assistant, and answers quickly enough to be a ghost.

## Run

```sh
scripts/coldread/coldread
scripts/coldread/coldread --model qwen3-4b-instruct-gguf
scripts/coldread/coldread --model unrager-4b-gguf --save /tmp/coldread-unrager.json
```

Defaults: `COLDREAD_BASE` or `http://100.91.211.44:8081/v1`, `COLDREAD_MODEL` or
`unrager-4b-gguf`. The model must already be warm; the gate sends one warm-up request
and keeps `enable_thinking` off so a reasoning model cannot spend its whole cap hidden.
It exits 0 when the score meets `--min-score` (default 8 of 11) and the median TTFT and
total latency stay within `--max-median-ttft-ms` (500 ms) and `--max-median-total-ms`
(1000 ms).

## Cases

`cases.json` holds eleven hand-written settled turns: eight where the person has a clear
continuation, and three silence cases (done, thanks, and an ambiguous "Hmm."). A
`continue` case passes when the suggestion is not `SKIP`, stays well formed, does not
echo the assistant, and mentions one of its intent words; a `skip` case passes only on
`SKIP`. Outcomes are counted as `pass`, `off-intent`, `missed-skip`, `echoed`,
`malformed`, or `error`.

Unrager Live (`unrager-4b-gguf`) is the reference model. Swap a newer Unrager build into
the same llama-swap entry and rerun the gate before shipping the swap.

#!/usr/bin/env python3
import argparse
import math
import shutil
import statistics
import subprocess
import tempfile
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
FRAMEWORKS = ROOT / 'build/deps/sparkle'


def build(folder, ref):
    folder.mkdir()
    if ref:
        revision = subprocess.check_output(
            ['git', 'rev-parse', '--verify', '--end-of-options', ref + '^{commit}'],
            cwd=ROOT, text=True).strip()
        archive = subprocess.check_output(['git', 'archive', revision, 'Sources'], cwd=ROOT)
        subprocess.run(['tar', '-xf', '-'], cwd=folder, input=archive, check=True)
    else:
        shutil.copytree(ROOT / 'Sources', folder / 'Sources')
    main = folder / 'Sources/main.swift'
    prefix, marker, _ = main.read_text().partition('let app = NSApplication.shared')
    if not marker:
        raise RuntimeError('Missing application entry point')
    main.write_text(prefix + '\n_ = NSApplication.shared\nLatency.run()\n')
    binary = folder / 'latency'
    subprocess.run(['swiftc', '-O', '-swift-version', '5', '-F', FRAMEWORKS,
                    '-Xlinker', '-rpath', '-Xlinker', FRAMEWORKS,
                    *sorted(main.parent.glob('*.swift')), ROOT / 'tools/latency.swift',
                    '-o', binary], cwd=folder, check=True)
    return binary


def measure_scenarios(binaries, rounds):
    print(f'24 virtual windows, 30 s warmup + 120 s measured, median of {rounds} runs')
    print('scenario      base_ms    new_ms  base_MiB   new_MiB  base_reads  new_reads')
    for scenario in ('snow', 'expose', 'piles', 'campfire'):
        samples = [[], []]
        for iteration in range(rounds):
            for side in ((0, 1) if iteration % 2 == 0 else (1, 0)):
                result = subprocess.check_output([binaries[side], scenario], text=True)
                cpu, rss, reads = result.split()
                samples[side].append((float(cpu), float(rss), int(reads)))
        medians = [statistics.median(row[i] for row in side) for i in range(3) for side in samples]
        print(f'{scenario:10}', *(f'{x:9.2f}' for x in medians[:4]), *(f'{x:10g}' for x in medians[4:]))


def main():
    parser = argparse.ArgumentParser(description='Measure virtual MacSnow engine calls, excluding compositor and display latency.')
    parser.add_argument('baseline', nargs='?', default='59bbe42')
    parser.add_argument('--rounds', type=int, default=4)
    parser.add_argument('--virtual', action='store_true',
                        help='Measure CPU time, peak RSS and window reads for virtual scenes')
    args = parser.parse_args()
    if args.rounds < 1:
        parser.error('rounds must be positive')
    if not (FRAMEWORKS / 'Sparkle.framework').exists():
        parser.error('Run ./tools/fetch_sparkle.sh first')
    with tempfile.TemporaryDirectory() as tmp:
        binaries = [build(Path(tmp) / 'baseline', args.baseline), build(Path(tmp) / 'working', None)]
        if args.virtual:
            measure_scenarios(binaries, args.rounds)
            return
        samples = [{}, {}]
        for iteration in range(args.rounds):
            for side in ((0, 1) if iteration % 2 == 0 else (1, 0)):
                flags = ['--verify-masks'] if side == 1 else []
                result = subprocess.check_output([binaries[side], *flags], cwd=tmp, text=True)
                for line in result.splitlines():
                    key, values = line.split()
                    samples[side].setdefault(key, []).extend(map(int, values.split(',')))
        print(f'{args.baseline} vs working tree, {args.rounds * 500} samples each, 24 virtual windows, microseconds')
        print('operation               base_p50  base_p95   new_p50   new_p95')
        for key in samples[0]:
            times = []
            for side in samples:
                seq = sorted(side[key])
                times.extend(seq[math.ceil(len(seq) * q) - 1] / 1000 for q in (0.5, 0.95))
            print(f'{key:22}', *(f'{x:9.2f}' for x in times))


if __name__ == '__main__':
    main()

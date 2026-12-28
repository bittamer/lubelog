// Prints one line per test, with recorded measurements, from the JSON report.
import { readFileSync } from 'node:fs';
const strip = (text) => text.replace(/\u001b\[\d+m/g, '');
const visit = (suite) => {
  for (const spec of suite.specs ?? []) for (const test of spec.tests) {
    const last = test.results.at(-1);
    console.log(`${(last?.status ?? 'none').padEnd(8)} ${test.projectName.padEnd(9)} ${spec.title} (${((last?.duration ?? 0) / 1000).toFixed(1)}s)`);
    for (const note of test.annotations) console.log(`           ${note.type}: ${(note.description ?? '').slice(0, 330)}`);
    if (last?.error) console.log(`           ${strip(last.error.message).split('\n').filter(Boolean).slice(0, 9).join('\n           ').slice(0, 900)}`);
  }
  suite.suites?.forEach(visit);
};
const report = JSON.parse(readFileSync(process.argv[2] ?? 'test-results/results.json', 'utf8'));
report.suites.forEach(visit);
console.log(JSON.stringify(report.stats));

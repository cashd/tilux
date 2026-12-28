// Only numbers that were measured, with how. Leave a number out rather than estimate it.
// Measure again for each released version.

export type Stat = { label: string; value: string } | { label: string; unit: string; tilux: number; aerospace: number };

export const stats: Stat[] = [
  { label: "Memory in use", value: "13.7 MB" },
  { label: "Processor", value: "Under 0.1% of one core" },
  { label: "Program size", unit: "MB", tilux: 0.6, aerospace: 9.8 },
];

// Memory: physical footprint, median of 10 readings in 5 minutes (13.3 to 13.8). Processor: 0.013% over 1 h 9 min awake,
// 0.07% during those 5 minutes. Both with build 009d007 on December 28, 2026. Size: 604,336 bytes in 40eac25, and 9,772,064.
export const conditions =
  "Measured in December 2026 with test builds of Tilux 0.1.0, during normal use with 6 windows on 6 workspaces, on a MacBook Pro with M5 Pro and macOS 27.3.1. Memory is the footprint that macOS reports. Program size compares the Apple silicon part of the main program with AeroSpace 0.20.3-Beta.";

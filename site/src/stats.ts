// Only numbers that were measured, with how. Leave a number out rather than estimate it.
// Measure again for each released version.

export type Comparison = { label: string; unit: string; tilux: number; aerospace: number };

export const comparisons: Comparison[] = [
  { label: "Memory", unit: "MB", tilux: 10.9, aerospace: 19.6 },
  { label: "Program size", unit: "MB", tilux: 0.6, aerospace: 7 },
];

// Memory: physical footprint while idle, median of 42 readings from 6 fresh starts per app, taking turns, 25 to 55 seconds
// after launch, with 4 windows on 2 workspaces. Tilux 10.6 to 10.9 (da27e4f), AeroSpace 19.5 to 20.1. A virtual Mac at
// GitHub (Apple M1, macOS 27.0.1): https://github.com/cashd/tilux/actions/runs/52351082683. That run was rejected for its
// switch times, which don't touch the memory readings.
// Size: the Apple silicon part of the main program, 554,896 bytes in 5f1b546 and 7,025,136 in AeroSpace.
export const conditions =
  "Measured in December 2026 with test builds of Tilux 0.1.0 and AeroSpace 0.23.0-Beta, just after launch with four windows open on a virtual Mac.";

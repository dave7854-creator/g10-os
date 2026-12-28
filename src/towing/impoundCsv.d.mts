export const IMPOUND_COLUMNS: string[];
export function encodeImpoundCsv(rows: string[][], safe?: boolean): string;
export function parseImpoundCsv(input: string): string[][];

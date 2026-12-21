/**
 * Table-aware medical Markdown chunker.
 * Keeps Markdown table headers attached when splitting large tables across chunks
 * and stamps source metadata at the top of every chunk.
 */
export function chunkMedicalMarkdown(
  rawMarkdown: string,
  headerPrefix: string,
  maxBodyChars = 1400
): string[] {
  const clean = (rawMarkdown || "").replace(/\r\n/g, "\n").trim();
  if (!clean) return [];

  const lines = clean.split("\n");
  const chunks: string[] = [];
  let buffer: string[] = [];
  let bufferLen = 0;

  let activeTableHeader: string[] | null = null;

  const isTableRow = (line: string) => {
    const trimmed = line.trim();
    return trimmed.startsWith("|") && trimmed.endsWith("|");
  };

  const isTableSeparator = (line: string) => {
    const trimmed = line.trim();
    return /^\|[\s:-]+\|/.test(trimmed);
  };

  const flushBuffer = () => {
    const text = buffer.join("\n").trim();
    if (text) {
      chunks.push(`${headerPrefix}\n${text}`);
    }
    buffer = [];
    bufferLen = 0;
  };

  for (let i = 0; i < lines.length; i++) {
    const line = lines[i];
    const trimmed = line.trim();

    // Track Markdown table header + separator pair so split table chunks retain column names
    if (
      isTableRow(trimmed) &&
      i + 1 < lines.length &&
      isTableSeparator(lines[i + 1].trim())
    ) {
      activeTableHeader = [line, lines[i + 1]];
    } else if (!isTableRow(trimmed) && trimmed !== "") {
      activeTableHeader = null;
    }

    const lineLen = line.length + 1;
    const isNewHeading = /^#{1,4}\s+/.test(trimmed);

    if (
      buffer.length > 0 &&
      (bufferLen + lineLen > maxBodyChars || (isNewHeading && bufferLen > maxBodyChars * 0.5))
    ) {
      flushBuffer();
      // If we are inside a Markdown table, carry its header rows into the next chunk
      if (activeTableHeader && isTableRow(trimmed) && !isTableSeparator(trimmed)) {
        buffer.push(...activeTableHeader);
        bufferLen += activeTableHeader.reduce((sum, h) => sum + h.length + 1, 0);
      }
    }

    buffer.push(line);
    bufferLen += lineLen;
  }

  flushBuffer();
  return chunks;
}

export interface GeminiPart {
  text?: string;
  thought?: boolean;
  inline_data?: { mime_type: string; data: string };
}

export interface GenerateOptions {
  temperature?: number;
  maxOutputTokens?: number;
  thinkingBudget?: number;
  responseMimeType?: string;
  responseSchema?: Record<string, unknown>;
}

const SLEEP = (ms: number) => new Promise((resolve) => setTimeout(resolve, ms));

async function fetchWithRetry(
  url: string,
  init: RequestInit,
  maxRetries = 2
): Promise<Response> {
  let attempt = 0;
  while (true) {
    const response = await fetch(url, init);
    if (response.status !== 429 && response.status !== 503) {
      return response;
    }
    if (attempt >= maxRetries) {
      return response;
    }
    // Exponential backoff with small jitter (2s -> 4s)
    const delayMs = 2000 * Math.pow(2, attempt) + Math.floor(Math.random() * 400);
    await SLEEP(delayMs);
    attempt += 1;
  }
}

export async function generateGeminiContent(
  apiKey: string,
  parts: GeminiPart[],
  options: GenerateOptions = {}
): Promise<string> {
  const url = `https://generativelanguage.googleapis.com/v1beta/models/gemini-2.5-flash:generateContent?key=${apiKey}`;

  const generationConfig: Record<string, unknown> = {
    maxOutputTokens: options.maxOutputTokens ?? 4096,
    thinkingConfig: {
      thinkingBudget: options.thinkingBudget ?? 0,
    },
  };
  if (typeof options.temperature === "number") {
    generationConfig.temperature = options.temperature;
  }
  if (options.responseMimeType) {
    generationConfig.responseMimeType = options.responseMimeType;
  }
  if (options.responseSchema) {
    generationConfig.responseSchema = options.responseSchema;
  }

  const body: Record<string, unknown> = {
    contents: [{ parts }],
    generationConfig,
  };

  const response = await fetchWithRetry(url, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify(body),
  });

  if (!response.ok) {
    const errText = await response.text();
    if (response.status === 429) {
      throw new Error(
        "Quota exceeded (429). The free tier is temporarily exhausted. Please wait 1 minute and try again."
      );
    }
    throw new Error(`Gemini Error: ${response.status} ${response.statusText} - ${errText}`);
  }

  const data = await response.json();
  const candidate = data?.candidates?.[0];
  const finishReason = candidate?.finishReason;
  const responseParts: GeminiPart[] = Array.isArray(candidate?.content?.parts)
    ? candidate.content.parts
    : [];

  // Join all non-thought text parts so multi-part responses are never truncated at parts[0]
  const textOutput = responseParts
    .filter((part) => !part.thought && typeof part.text === "string")
    .map((part) => part.text as string)
    .join("");

  if (finishReason && finishReason !== "STOP") {
    console.warn("Gemini non-STOP finishReason:", finishReason, {
      partCount: responseParts.length,
      textLength: textOutput.length,
    });
  }

  if (!textOutput.trim() && finishReason && finishReason !== "STOP") {
    throw new Error(`Gemini stopped early (${finishReason}). Please try rephrasing your question.`);
  }

  return textOutput;
}

export async function embedDocumentsBatch(
  apiKey: string,
  texts: string[],
  dimensionality = 768
): Promise<number[][]> {
  if (texts.length === 0) return [];

  const url = `https://generativelanguage.googleapis.com/v1beta/models/gemini-embedding-001:batchEmbedContents?key=${apiKey}`;
  const allEmbeddings: number[][] = [];

  // Process in safe chunks of 50 requests per batch call
  for (let i = 0; i < texts.length; i += 50) {
    const slice = texts.slice(i, i + 50);
    const requests = slice.map((text) => ({
      model: "models/gemini-embedding-001",
      content: { parts: [{ text }] },
      taskType: "RETRIEVAL_DOCUMENT",
      outputDimensionality: dimensionality,
    }));

    const response = await fetchWithRetry(url, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ requests }),
    });

    if (!response.ok) {
      const errText = await response.text();
      if (response.status === 429) {
        throw new Error(
          "Quota exceeded (429) while indexing embeddings. Please wait 1 minute and try Sync again."
        );
      }
      throw new Error(`Gemini Embedding Error: ${response.status} ${response.statusText} - ${errText}`);
    }

    const data = await response.json();
    const embeddings = data?.embeddings || [];
    if (embeddings.length !== slice.length) {
      throw new Error("Mismatch between chunk count and returned embedding count.");
    }
    for (const emb of embeddings) {
      allEmbeddings.push(emb.values);
    }
  }

  return allEmbeddings;
}

export async function embedQueryText(
  apiKey: string,
  text: string,
  dimensionality = 768
): Promise<number[]> {
  const url = `https://generativelanguage.googleapis.com/v1beta/models/gemini-embedding-001:embedContent?key=${apiKey}`;

  const response = await fetchWithRetry(url, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({
      model: "models/gemini-embedding-001",
      content: { parts: [{ text }] },
      taskType: "RETRIEVAL_QUERY",
      outputDimensionality: dimensionality,
    }),
  });

  if (!response.ok) {
    const errText = await response.text();
    if (response.status === 429) {
      throw new Error(
        "Quota exceeded (429). The free tier is temporarily exhausted. Please wait 1 minute and try again."
      );
    }
    throw new Error(`Gemini Query Embedding Error: ${response.status} ${response.statusText} - ${errText}`);
  }

  const data = await response.json();
  const values = data?.embedding?.values;
  if (!Array.isArray(values) || values.length !== dimensionality) {
    throw new Error("Invalid embedding vector returned for query.");
  }
  return values;
}

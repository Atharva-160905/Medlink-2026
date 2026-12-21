import { supabase } from './supabase';

/**
 * Invoke the secure `gemini-ai` Supabase Edge Function.
 * All Gemini API calls, embeddings, and secret handling run server-side in Deno.
 */
async function invokeGeminiEdgeFunction(payload) {
    const { data, error } = await supabase.functions.invoke('gemini-ai', {
        body: payload
    });

    if (error) {
        let errorMessage = error.message || 'AI request failed';
        try {
            if (error.context && typeof error.context.json === 'function') {
                const errBody = await error.context.json();
                if (errBody?.error) {
                    errorMessage = errBody.error;
                }
            }
        } catch {
            // Keep original error message if response body isn't JSON
        }
        throw new Error(errorMessage);
    }

    if (data?.error) {
        throw new Error(data.error);
    }

    return data || {};
}

/**
 * Single-pass document ingestion: extracts full structured Markdown (for RAG chunks),
 * generates the patient-friendly summary, and stores 768-dim vector chunks in Postgres.
 */
export async function ingestDocumentForRag(documentId, forceRegenerate = false) {
    return await invokeGeminiEdgeFunction({
        action: 'ingest-document',
        documentId,
        forceRegenerate
    });
}

/**
 * Index a doctor-issued prescription (medication text + any attached PDF/image files)
 * into Postgres vector chunks for that patient & prescribing doctor.
 */
export async function ingestPrescriptionForRag(prescriptionId) {
    return await invokeGeminiEdgeFunction({
        action: 'ingest-prescription',
        prescriptionId
    });
}

/**
 * Conversational Hybrid RAG query across indexed medical records and prescriptions.
 * Strictly scoped to the authenticated patient (or an active linked patient for doctors).
 */
export async function askRecordsRag({ query, patientId = null, history = [] }) {
    return await invokeGeminiEdgeFunction({
        action: 'rag-chat',
        query,
        patientId,
        history
    });
}

/**
 * Generate medical summary directly from a file in Supabase Storage (`patient_documents`)
 * via the `gemini-ai` Edge Function (Storage RLS verified on the server).
 */
export async function generateMedicalSummaryFromStorage(storagePath, filename = '') {
    const data = await invokeGeminiEdgeFunction({
        action: 'summarize-document',
        storagePath,
        filename
    });
    return data?.text || '';
}

export async function generateMedicalSummary(input, filename = '') {
    if (!input) {
        throw new Error('No document or text available for extraction');
    }

    if (typeof input === 'object' && input.storagePath) {
        return await generateMedicalSummaryFromStorage(
            input.storagePath,
            input.filename || filename
        );
    }

    // Fallback for raw OCR text
    const data = await invokeGeminiEdgeFunction({
        action: 'summarize-text',
        text: String(input)
    });
    return data?.text || '';
}

export async function explainMedicalTerm(term) {
    if (!term || term.trim().length === 0) return 'Please ask a medical term.';

    try {
        const data = await invokeGeminiEdgeFunction({
            action: 'explain-term',
            term: term.trim()
        });
        return data?.text || '';
    } catch (e) {
        return `Error: ${e.message}`;
    }
}

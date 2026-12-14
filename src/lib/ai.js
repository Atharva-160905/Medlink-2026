import { supabase } from './supabase';

/**
 * Invoke the secure `gemini-ai` Supabase Edge Function.
 * All Gemini API calls and secret handling run server-side in Deno.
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

    return data?.text || '';
}

/**
 * Generate medical summary directly from a file in Supabase Storage (`patient_documents`)
 * via the `gemini-ai` Edge Function (Storage RLS verified on the server).
 */
export async function generateMedicalSummaryFromStorage(storagePath, filename = '') {
    return await invokeGeminiEdgeFunction({
        action: 'summarize-document',
        storagePath,
        filename
    });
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
    return await invokeGeminiEdgeFunction({
        action: 'summarize-text',
        text: String(input)
    });
}

export async function explainMedicalTerm(term) {
    if (!term || term.trim().length === 0) return 'Please ask a medical term.';

    try {
        return await invokeGeminiEdgeFunction({
            action: 'explain-term',
            term: term.trim()
        });
    } catch (e) {
        return `Error: ${e.message}`;
    }
}

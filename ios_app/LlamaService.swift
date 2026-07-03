import Foundation

class LlamaService {
    private var model: OpaquePointer?
    private var isLoaded = false

    static let shared = LlamaService()
    private init() {}

    func loadModel(completion: @escaping (Bool, String?) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            guard let modelPath = Bundle.main.path(forResource: "Qwen", ofType: "gguf") else {
                DispatchQueue.main.async { completion(false, "Model file not found") }
                return
            }

            llama_backend_init()

            var modelParams = llama_model_default_params()
            modelParams.n_gpu_layers = 0

            self.model = llama_model_load_from_file(modelPath, modelParams)
            guard self.model != nil else {
                DispatchQueue.main.async { completion(false, "Failed to load model") }
                return
            }

            self.isLoaded = true
            DispatchQueue.main.async { completion(true, nil) }
        }
    }

    func generateResponse(prompt: String, completion: @escaping (String) -> Void) {
        guard isLoaded, let model = model else {
            completion("Error: Model not loaded")
            return
        }

        DispatchQueue.global(qos: .userInitiated).async {

            // Context window. Large enough for rich prompts + long answers:
            // up to ~8192 input + ~8192 generated = 16384.
            var contextParams = llama_context_default_params()
            contextParams.n_ctx = 16384
            contextParams.n_threads = 4
            contextParams.n_threads_batch = 4

            guard let context = llama_new_context_with_model(model, contextParams) else {
                DispatchQueue.main.async { completion("Error: Failed to create context") }
                return
            }
            defer { llama_free(context) }

            // Qwen3 ChatML format
            let formattedPrompt = "<|im_start|>system\nYou are Qwen, created by Alibaba Cloud. You are a helpful assistant.<|im_end|>\n<|im_start|>user\n\(prompt)<|im_end|>\n<|im_start|>assistant\n"

            let maxTokens = 8192
            var tokens = [llama_token](repeating: 0, count: maxTokens)
            let vocab = llama_model_get_vocab(model)

            let nTokens = llama_tokenize(
                vocab,
                formattedPrompt,
                Int32(formattedPrompt.utf8.count),
                &tokens,
                Int32(maxTokens),
                true,
                true
            )

            guard nTokens > 0 else {
                DispatchQueue.main.async { completion("Error: Tokenization failed") }
                return
            }

            // Guard against a prompt so long there's no room left to answer.
            // 8192 input still leaves ~4096 tokens for the response.
            if nTokens >= 12288 {
                DispatchQueue.main.async {
                    completion("The question and document context are too long. Try asking a more specific question or selecting fewer PDFs.")
                }
                return
            }

            print("[Llama] Input tokens: \(nTokens) / 16384")

            var batch = llama_batch_init(Int32(nTokens), 0, 1)
            for i in 0..<Int(nTokens) {
                batch.token[i] = tokens[i]
                batch.pos[i] = Int32(i)
                batch.n_seq_id[i] = 1
                batch.seq_id[i]![0] = 0
                batch.logits[i] = 0
            }
            batch.logits[Int(nTokens) - 1] = 1
            batch.n_tokens = nTokens

            if llama_decode(context, batch) != 0 {
                llama_batch_free(batch)
                DispatchQueue.main.async { completion("Error: Decode failed") }
                return
            }
            llama_batch_free(batch)

            var response = ""
            // Response budget = whatever context remains after the prompt.
            // Capped so answers stay complete but don't ramble.
            let maxNewTokens = min(4096, 16384 - Int(nTokens))
            var nCur = Int(nTokens)

            // Sampler order: temp → top_k → top_p → dist
            let sparams = llama_sampler_chain_default_params()
            let sampler = llama_sampler_chain_init(sparams)
            llama_sampler_chain_add(sampler, llama_sampler_init_temp(0.2))
            llama_sampler_chain_add(sampler, llama_sampler_init_top_k(40))
            llama_sampler_chain_add(sampler, llama_sampler_init_top_p(0.85, 1))
            llama_sampler_chain_add(sampler, llama_sampler_init_dist(1234))
            defer { llama_sampler_free(sampler) }

            for _ in 0..<maxNewTokens {
                let newTokenId = llama_sampler_sample(sampler, context, -1)
                if llama_vocab_is_eog(vocab, newTokenId) { break }

                var tokenStr = [CChar](repeating: 0, count: 256)
                let nChars = llama_token_to_piece(vocab, newTokenId, &tokenStr, 256, 0, true)

                if nChars > 0 {
                    let piece = String(
                        bytes: tokenStr.prefix(Int(nChars)).map { UInt8(bitPattern: $0) },
                        encoding: .utf8
                    ) ?? ""
                    response += piece
                }

                var nextBatch = llama_batch_init(1, 0, 1)
                nextBatch.token[0] = newTokenId
                nextBatch.pos[0] = Int32(nCur)
                nextBatch.n_seq_id[0] = 1
                nextBatch.seq_id[0]![0] = 0
                nextBatch.logits[0] = 1
                nextBatch.n_tokens = 1

                if llama_decode(context, nextBatch) != 0 {
                    llama_batch_free(nextBatch)
                    break
                }
                llama_batch_free(nextBatch)
                nCur += 1
            }

            // Clean response — strip chat tokens and thinking tags
            var clean = response
            if let r = clean.range(of: "<|im_start|>") {
                clean = String(clean[clean.startIndex..<r.lowerBound])
            }
            if let r = clean.range(of: "<|im_end|>") {
                clean = String(clean[clean.startIndex..<r.lowerBound])
            }
            if let start = clean.range(of: "<think>"),
               let end = clean.range(of: "</think>") {
                let _ = start
                clean = String(clean[end.upperBound...])
                    .trimmingCharacters(in: .whitespacesAndNewlines)
            }
            clean = clean.trimmingCharacters(in: .whitespacesAndNewlines)

            print("[Llama] Output tokens: \(nCur - Int(nTokens)) | Response: \(clean.count) chars")

            DispatchQueue.main.async {
                completion(clean.isEmpty ? "No response generated." : clean)
            }
        }
    }

    func unload() {
        if let model = model {
            llama_model_free(model)
            self.model = nil
        }
        llama_backend_free()
        isLoaded = false
    }
}

import Foundation

class EmbeddingService {
    static let shared = EmbeddingService()
    
    private var model: OpaquePointer?
    private var isLoaded = false
    
    private init() {}
    
    // For iPad — loads from bundle
    func loadModel(completion: @escaping (Bool, String?) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            guard let modelPath = Bundle.main.path(forResource: "nomic-embed", ofType: "gguf") else {
                DispatchQueue.main.async {
                    completion(false, "Nomic embedding model not found")
                }
                return
            }
            self.loadFromPath(modelPath, completion: completion)
        }
    }
    
    // For Mac — loads from full path
    func loadModelFromPath(_ path: String, completion: @escaping (Bool, String?) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            self.loadFromPath(path, completion: completion)
        }
    }
    
    // Direct model injection
    func loadModelDirect(model: OpaquePointer) {
        self.model = model
        self.isLoaded = true
        print("[Embed] Model loaded directly")
    }
    
    private func loadFromPath(_ modelPath: String, completion: @escaping (Bool, String?) -> Void) {
        var modelParams = llama_model_default_params()
        modelParams.n_gpu_layers = 0
        
        self.model = llama_model_load_from_file(modelPath, modelParams)
        
        guard self.model != nil else {
            DispatchQueue.main.async {
                completion(false, "Failed to load embedding model")
            }
            return
        }
        
        self.isLoaded = true
        
        DispatchQueue.main.async {
            completion(true, nil)
        }
    }
    
    func embed(text: String) -> [Float]? {
        guard isLoaded, let model = model else {
            print("[Embed] Model not loaded")
            return nil
        }
        
        var contextParams = llama_context_default_params()
        contextParams.n_ctx = 512
        contextParams.n_threads = 4
        contextParams.embeddings = true
        
        guard let context = llama_new_context_with_model(model, contextParams) else {
            print("[Embed] Failed to create context")
            return nil
        }
        defer { llama_free(context) }
        
        let maxTokens = 512
        var tokens = [llama_token](repeating: 0, count: maxTokens)
        let vocab = llama_model_get_vocab(model)
        
        let nTokens = llama_tokenize(
            vocab,
            text,
            Int32(text.utf8.count),
            &tokens,
            Int32(maxTokens),
            true,
            true
        )
        
        guard nTokens > 0 else {
            print("[Embed] Tokenization failed")
            return nil
        }
        
        var batch = llama_batch_init(Int32(nTokens), 0, 1)
        for i in 0..<Int(nTokens) {
            batch.token[i] = tokens[i]
            batch.pos[i] = Int32(i)
            batch.n_seq_id[i] = 1
            batch.seq_id[i]![0] = 0
            batch.logits[i] = 1
        }
        batch.n_tokens = nTokens
        
        guard llama_decode(context, batch) == 0 else {
            llama_batch_free(batch)
            print("[Embed] Decode failed")
            return nil
        }
        llama_batch_free(batch)
        
        let nEmbd = Int(llama_model_n_embd(model))
        guard nEmbd > 0 else {
            print("[Embed] No embedding dimensions")
            return nil
        }
        
        guard let embedPtr = llama_get_embeddings_seq(context, 0) else {
            print("[Embed] Failed to get embeddings seq, trying fallback")
            guard let fallbackPtr = llama_get_embeddings(context) else {
                print("[Embed] Fallback also failed")
                return nil
            }
            var embedding = [Float](repeating: 0, count: nEmbd)
            for i in 0..<nEmbd { embedding[i] = fallbackPtr[i] }
            return normalize(embedding)
        }
        
        var embedding = [Float](repeating: 0, count: nEmbd)
        for i in 0..<nEmbd { embedding[i] = embedPtr[i] }
        
        let result = normalize(embedding)
        print("[Embed] Success — size: \(nEmbd), first 3 values: \(result.prefix(3))")
        return result
    }
    
    private func normalize(_ embedding: [Float]) -> [Float] {
        var norm: Float = 0
        for v in embedding { norm += v * v }
        norm = sqrt(norm)
        guard norm > 0 else { return embedding }
        return embedding.map { $0 / norm }
    }
    
    func unload() {
        if let model = model {
            llama_model_free(model)
            self.model = nil
        }
        isLoaded = false
    }
}

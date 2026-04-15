#pragma once
#ifdef __cplusplus
extern "C" {
#endif

typedef struct FAISSIndex FAISSIndex;

// Create a flat L2 index with given dimensions
FAISSIndex* faiss_index_create(int dimensions);

// Add a vector to the index (also stores the text)
void faiss_index_add(FAISSIndex* index, float* vector, int dimensions);

// Search top k nearest vectors, returns indices
void faiss_index_search(FAISSIndex* index, float* query, int dimensions, int k, long* indices, float* distances);

// Get total number of vectors in index
long faiss_index_count(FAISSIndex* index);

// Save index to file path
void faiss_index_save(FAISSIndex* index, const char* path);

// Load index from file path
FAISSIndex* faiss_index_load(const char* path);

// Free index memory
void faiss_index_free(FAISSIndex* index);

// Reset index
void faiss_index_reset(FAISSIndex* index);

#ifdef __cplusplus
}
#endif

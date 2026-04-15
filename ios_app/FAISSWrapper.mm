#import "FAISSBridge.h"
#import <faiss/IndexFlat.h>
#import <faiss/index_io.h>
#import <faiss/Index.h>
#import <vector>

struct FAISSIndex {
    faiss::IndexFlatL2* index;
    int dimensions;
};

FAISSIndex* faiss_index_create(int dimensions) {
    FAISSIndex* wrapper = new FAISSIndex();
    wrapper->index = new faiss::IndexFlatL2(dimensions);
    wrapper->dimensions = dimensions;
    return wrapper;
}

void faiss_index_add(FAISSIndex* wrapper, float* vector, int dimensions) {
    if (wrapper && wrapper->index) {
        wrapper->index->add(1, vector);
    }
}

void faiss_index_search(FAISSIndex* wrapper, float* query, int dimensions, int k, long* indices, float* distances) {
    if (wrapper && wrapper->index) {
        std::vector<int64_t> idx(k, -1);
        std::vector<float> dist(k, 0.0f);
        wrapper->index->search(1, query, k, dist.data(), idx.data());
        for (int i = 0; i < k; i++) {
            indices[i] = (long)idx[i];
            distances[i] = dist[i];
        }
    }
}

long faiss_index_count(FAISSIndex* wrapper) {
    if (wrapper && wrapper->index) {
        return (long)wrapper->index->ntotal;
    }
    return 0;
}

void faiss_index_save(FAISSIndex* wrapper, const char* path) {
    if (wrapper && wrapper->index) {
        faiss::write_index(wrapper->index, path);
    }
}

FAISSIndex* faiss_index_load(const char* path) {
    FAISSIndex* wrapper = new FAISSIndex();
    faiss::Index* base = faiss::read_index(path);
    wrapper->index = dynamic_cast<faiss::IndexFlatL2*>(base);
    if (wrapper->index) {
        wrapper->dimensions = (int)wrapper->index->d;
    }
    return wrapper;
}

void faiss_index_free(FAISSIndex* wrapper) {
    if (wrapper) {
        delete wrapper->index;
        delete wrapper;
    }
}

void faiss_index_reset(FAISSIndex* wrapper) {
    if (wrapper && wrapper->index) {
        wrapper->index->reset();
    }
}

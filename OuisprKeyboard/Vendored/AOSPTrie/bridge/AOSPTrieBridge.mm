// AOSP-inspired trie engine for Ouispr. Apache 2.0.
// ObjC++ implementation -- bridges C++ trie engine to ObjC for Swift interop.

#import "AOSPTrieBridge.h"

#include "ouispr_trie.h"
#include "ouispr_scorer.h"
#include "ouispr_proximity.h"
#include "ouispr_ngram.h"

#include <algorithm>
#include <cstring>

#include <vector>
#include <pthread.h>

// Readers hold the shared side for the length of one query; load, unload and the
// cost tables take the exclusive side. WHY: AOSPTrieEngine.load unmaps the trie on
// the main thread and maps the next one on its load queue, while the suggestion
// queue and the space bar (main) may be walking the mapped pages. Without this,
// a query that overlaps a reload reads unmapped memory. Same design as AOSP
// LatinIME's ExpandableBinaryDictionary (ReentrantReadWriteLock around the native
// dictionary). Never call a locking method from inside another one: a reader that
// re-enters while a writer waits deadlocks.
namespace {
struct ReadGuard {
    pthread_rwlock_t *lock;
    explicit ReadGuard(pthread_rwlock_t *l) : lock(l) { pthread_rwlock_rdlock(lock); }
    ~ReadGuard() { pthread_rwlock_unlock(lock); }
};
struct WriteGuard {
    pthread_rwlock_t *lock;
    explicit WriteGuard(pthread_rwlock_t *l) : lock(l) { pthread_rwlock_wrlock(lock); }
    ~WriteGuard() { pthread_rwlock_unlock(lock); }
};
}

// ---------- AOSPTrieResult ----------

@implementation AOSPTrieResult
@end

// ---------- AOSPTrieBridge ----------

@implementation AOSPTrieBridge {
    ouispr::Trie _trie;
    ouispr::Scorer _scorer;
    ouispr::ProximityMap _proximityMap;
    ouispr::AccentCostTable _accentCosts;
    BOOL _loaded;
    ouispr::NgramEngine* _ngramEngine;
    pthread_rwlock_t _lock;
}

// How much better than a weak word typed exactly a candidate must score to replace it
// (French long-tail vocabulary, see Trie::wordIsTrusted). 1.5 kept every gain of the
// larger dictionary on real sentences and cost < 0.1 pt on isolated common words.
static constexpr float kWeakWordMargin = 1.5f;

- (instancetype)init {
    self = [super init];
    if (self) {
        _loaded = NO;
        pthread_rwlock_init(&_lock, NULL);
        _ngramEngine = new ouispr::NgramEngine();
        // Both tables are members with a stable address, so the scorer is wired to them
        // once here. Until OuisprCore installs their contents they are neutral: every
        // substitution costs 1.0 and no accent pair is related, which degrades to plain
        // edit distance rather than to wrong scores.
        _scorer.setProximityMap(&_proximityMap);
        _scorer.setAccentCostTable(&_accentCosts);
    }
    return self;
}

- (void)dealloc {
    _trie.unload();
    delete _ngramEngine;
    pthread_rwlock_destroy(&_lock);
}

- (BOOL)loadDictionaryAtPath:(NSString *)path {
    WriteGuard guard(&_lock);
    _trie.unload();
    _loaded = NO;

    bool success = _trie.loadMmap([path UTF8String]);
    if (success) {
        _loaded = YES;
    }
    return success ? YES : NO;
}

- (void)unloadDictionary {
    WriteGuard guard(&_lock);
    _trie.unload();
    _loaded = NO;
}

- (BOOL)isLoaded {
    ReadGuard guard(&_lock);
    return _loaded;
}

/// Helper: convert NSString to uint16_t buffer.
/// Returns the number of UTF-16 code units written.
static int convertString(NSString *str, uint16_t *buffer, int bufferSize) {
    NSUInteger len = [str length];
    if ((int)len > bufferSize) len = bufferSize;
    [str getCharacters:buffer range:NSMakeRange(0, len)];
    return (int)len;
}

- (nullable AOSPTrieResult *)spellCheck:(NSString *)word maxEditDistance:(float)maxDist {
    ReadGuard guard(&_lock);
    if (!_loaded || [word length] == 0) return nil;

    // Convert input word to UTF-16 buffer
    uint16_t inputBuf[256];
    int inputLen = convertString(word, inputBuf, 256);
    if (inputLen == 0) return nil;

    // Run correction
    std::vector<ouispr::Candidate> candidates = _scorer.correct(
        _trie, inputBuf, inputLen, maxDist, 5
    );

    if (candidates.empty()) return nil;

    // Check if first result matches the input (word is correct)
    NSString *firstWord = [NSString stringWithUTF8String:candidates[0].word];
    if ([firstWord isEqualToString:word]) return nil;
    if ([self keepsWeakWord:word buffer:inputBuf length:inputLen candidates:candidates]) return nil;

    // Build result
    AOSPTrieResult *result = [[AOSPTrieResult alloc] init];
    result.correction = firstWord;
    result.score = candidates[0].score;

    NSMutableArray<NSString *> *alts = [NSMutableArray array];
    for (size_t i = 1; i < candidates.size() && i <= 2; i++) {
        NSString *alt = [NSString stringWithUTF8String:candidates[i].word];
        [alts addObject:alt];
    }
    result.alternatives = [alts copy];

    return result;
}

/// A weak dictionary word typed exactly (see `wordIsTrusted:`) stays unless the best
/// candidate outscores it by kWeakWordMargin. Words that are not weak: always NO.
- (BOOL)keepsWeakWord:(NSString *)word
               buffer:(const uint16_t *)buffer
               length:(int)length
           candidates:(const std::vector<ouispr::Candidate> &)candidates {
    if (!_trie.wordExists(buffer, length) || _trie.wordIsTrusted(buffer, length)) return NO;
    const char *utf8 = [word UTF8String];
    float exact = 0.0f;
    for (const auto &c : candidates) {
        if (std::strcmp(c.word, utf8) == 0) exact = std::max(exact, c.score);
    }
    return candidates[0].score <= kWeakWordMargin * exact;
}

- (NSArray<NSString *> *)nearbyWords:(NSString *)word maxEditDistance:(float)maxDist maxResults:(NSUInteger)maxResults {
    ReadGuard guard(&_lock);
    if (!_loaded || [word length] == 0) return @[];

    uint16_t inputBuf[256];
    int inputLen = convertString(word, inputBuf, 256);
    if (inputLen == 0) return @[];

    std::vector<ouispr::Candidate> candidates = _scorer.correct(
        _trie, inputBuf, inputLen, maxDist, (int)maxResults + 1
    );

    NSMutableArray<NSString *> *result = [NSMutableArray arrayWithCapacity:candidates.size()];
    for (const auto& c : candidates) {
        NSString *w = [NSString stringWithUTF8String:c.word];
        // Skip exact match — caller already knows the input word
        if (![w isEqualToString:word]) {
            [result addObject:w];
        }
        if ([result count] >= maxResults) break;
    }
    return [result copy];
}

- (BOOL)wordExists:(NSString *)word {
    ReadGuard guard(&_lock);
    if (!_loaded || [word length] == 0) return NO;

    uint16_t buf[256];
    int len = convertString(word, buf, 256);
    return _trie.wordExists(buf, len) ? YES : NO;
}

- (BOOL)wordIsTrusted:(NSString *)word {
    ReadGuard guard(&_lock);
    if (!_loaded || [word length] == 0) return NO;

    uint16_t buf[256];
    int len = convertString(word, buf, 256);
    return _trie.wordIsTrusted(buf, len) ? YES : NO;
}

- (NSInteger)getFrequency:(NSString *)word {
    ReadGuard guard(&_lock);
    if (!_loaded || [word length] == 0) return 0;

    uint16_t buf[256];
    int len = convertString(word, buf, 256);
    return (NSInteger)_trie.getFrequency(buf, len);
}

- (NSUInteger)wordCount {
    ReadGuard guard(&_lock);
    if (!_loaded) return 0;
    return (NSUInteger)_trie.wordCount();
}

- (BOOL)setProximityTableWithCharacters:(NSData *)characters distances:(NSData *)distances {
    WriteGuard guard(&_lock);
    NSUInteger count = characters.length / sizeof(uint16_t);
    if (count == 0 || distances.length != count * count * sizeof(float)) return NO;

    return _proximityMap.setTable(static_cast<const uint16_t *>(characters.bytes),
                                  (int)count,
                                  static_cast<const float *>(distances.bytes)) ? YES : NO;
}

- (BOOL)setAccentCostsFrom:(NSData *)from to:(NSData *)to costs:(NSData *)costs {
    WriteGuard guard(&_lock);
    NSUInteger count = from.length / sizeof(uint16_t);
    if (count == 0 || to.length != from.length || costs.length != count * sizeof(float)) return NO;

    return _accentCosts.setPairs(static_cast<const uint16_t *>(from.bytes),
                                 static_cast<const uint16_t *>(to.bytes),
                                 static_cast<const float *>(costs.bytes),
                                 (int)count) ? YES : NO;
}

// --- N-gram prediction methods ---

- (BOOL)loadNgramsAtPath:(NSString *)path {
    WriteGuard guard(&_lock);
    _ngramEngine->unload();
    return _ngramEngine->load([path UTF8String]) ? YES : NO;
}

- (void)unloadNgrams {
    WriteGuard guard(&_lock);
    _ngramEngine->unload();
}

- (BOOL)ngramsLoaded {
    ReadGuard guard(&_lock);
    return _ngramEngine->isLoaded() ? YES : NO;
}

- (NSArray<NSString *> *)predictAfterWord:(NSString *)word maxResults:(NSUInteger)max {
    ReadGuard guard(&_lock);
    if (!_ngramEngine->isLoaded() || [word length] == 0) return @[];

    auto results = _ngramEngine->predictAfterWord([word UTF8String], (size_t)max);

    NSMutableArray<NSString *> *predictions = [NSMutableArray arrayWithCapacity:results.size()];
    for (const auto& r : results) {
        [predictions addObject:[NSString stringWithUTF8String:r.word.c_str()]];
    }
    return [predictions copy];
}

- (NSArray<NSString *> *)predictAfterWord1:(NSString *)word1 word2:(NSString *)word2 maxResults:(NSUInteger)max {
    ReadGuard guard(&_lock);
    if (!_ngramEngine->isLoaded() || [word1 length] == 0 || [word2 length] == 0) return @[];

    auto results = _ngramEngine->predictAfterWords(
        [word1 UTF8String], [word2 UTF8String], (size_t)max
    );

    NSMutableArray<NSString *> *predictions = [NSMutableArray arrayWithCapacity:results.size()];
    for (const auto& r : results) {
        [predictions addObject:[NSString stringWithUTF8String:r.word.c_str()]];
    }
    return [predictions copy];
}

- (uint16_t)bigramScoreForWord:(NSString *)word afterWord:(NSString *)prevWord {
    ReadGuard guard(&_lock);
    if (!_ngramEngine->isLoaded() || [word length] == 0 || [prevWord length] == 0) return 0;
    return _ngramEngine->bigramScore([prevWord UTF8String], [word UTF8String]);
}

@end

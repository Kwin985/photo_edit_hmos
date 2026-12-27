//! 算子级操作缓存（OpCache）
//! 借鉴 libvips：操作名+参数哈希 LRU，副作用发 invalidate 级联失效
//! 编辑器反复求值同参数极常见，命中后 UI 响应从数百毫秒降到个位数毫秒

use std::collections::HashMap;
use std::hash::{Hash, Hasher};

/// 操作缓存键：算子 ID + 参数哈希 + 输入版本号
#[derive(Clone, Debug, PartialEq, Eq, Hash)]
pub struct OpKey {
    pub op_id: u64,
    pub param_hash: u64,
    pub input_version: u64,  // 输入图层/文档修订号，用于级联失效
}

/// 缓存条目
struct CacheEntry {
    key: OpKey,
    result: Vec<u8>,      // 缓存的像素结果（RGBA8）
    width: u32,
    height: u32,
    access_count: u64,    // LRU 使用
    last_access: u64,
}

/// LRU 操作缓存
pub struct OpCache {
    entries: HashMap<OpKey, CacheEntry>,
    order: Vec<OpKey>,    // LRU 顺序，最前是最久未使用
    max_entries: usize,
    access_counter: u64,
    hits: u64,
    misses: u64,
}

impl OpCache {
    pub fn new(max_entries: usize) -> Self {
        Self {
            entries: HashMap::with_capacity(max_entries),
            order: Vec::with_capacity(max_entries),
            max_entries,
            access_counter: 0,
            hits: 0,
            misses: 0,
        }
    }

    /// 查询缓存，命中返回结果，未命中返回 None
    pub fn get(&mut self, key: &OpKey) -> Option<&[u8]> {
        self.access_counter += 1;
        if let Some(entry) = self.entries.get_mut(key) {
            self.hits += 1;
            entry.access_count = self.access_counter;
            entry.last_access = self.access_counter;
            // 移到 LRU 尾部（最近使用）
            self.order.retain(|k| k != key);
            self.order.push(key.clone());
            return Some(&entry.result);
        }
        self.misses += 1;
        None
    }

    /// 插入缓存结果
    pub fn insert(&mut self, key: OpKey, result: Vec<u8>, width: u32, height: u32) {
        self.access_counter += 1;
        if self.max_entries == 0 {
            return;
        }
        // 同一 key 重复插入时先移除旧条目，避免 order 出现重复项导致 LRU 淘汰误删。
        self.entries.remove(&key);
        self.order.retain(|k| k != &key);
        if self.entries.len() >= self.max_entries {
            // 淘汰最久未使用的
            if let Some(lru_key) = self.order.first().cloned() {
                self.entries.remove(&lru_key);
                self.order.remove(0);
            }
        }

        let entry = CacheEntry {
            key: key.clone(),
            result,
            width,
            height,
            access_count: self.access_counter,
            last_access: self.access_counter,
        };
        self.entries.insert(key.clone(), entry);
        self.order.push(key);
    }

    /// 根据输入版本号失效（级联失效：输入图层修改）
    pub fn invalidate_by_input(&mut self, input_version: u64) {
        let to_remove: Vec<OpKey> = self.entries.keys()
            .filter(|k| k.input_version == input_version)
            .cloned()
            .collect();
        for key in to_remove {
            self.entries.remove(&key);
            self.order.retain(|k| k != &key);
        }
    }

    /// 清空所有缓存并重置统计
    pub fn clear(&mut self) {
        self.entries.clear();
        self.order.clear();
        self.access_counter = 0;
        self.hits = 0;
        self.misses = 0;
    }

    /// 获取命中率
    pub fn hit_rate(&self) -> f32 {
        let total = self.hits + self.misses;
        if total == 0 { return 0.0; }
        self.hits as f32 / total as f32
    }

    /// 获取统计信息
    pub fn stats(&self) -> (usize, usize, f32) {
        (self.entries.len(), self.max_entries, self.hit_rate())
    }

    /// 命中次数（验收/诊断用）
    pub fn hits(&self) -> u64 {
        self.hits
    }

    /// 未命中次数（验收/诊断用）
    pub fn misses(&self) -> u64 {
        self.misses
    }

    /// 当前缓存条目数（验收/诊断用）
    pub fn len(&self) -> usize {
        self.entries.len()
    }

    /// 缓存是否为空
    pub fn is_empty(&self) -> bool {
        self.entries.is_empty()
    }
}

/// 参数哈希工具：将任意参数组合为 u64 哈希
pub fn hash_params(params: &[u64]) -> u64 {
    let mut hasher = std::collections::hash_map::DefaultHasher::new();
    for p in params {
        p.hash(&mut hasher);
    }
    hasher.finish()
}

#[cfg(test)]
mod op_cache_tests {
    use super::*;

    #[test]
    fn cache_miss_then_hit() {
        let mut cache = OpCache::new(10);
        let key = OpKey { op_id: 1, param_hash: 100, input_version: 1 };
        
        // 首次查询未命中
        assert!(cache.get(&key).is_none());
        
        // 插入结果
        cache.insert(key.clone(), vec![1,2,3,4], 2, 2);
        
        // 第二次命中
        let result = cache.get(&key).unwrap();
        assert_eq!(result, &[1,2,3,4]);
    }

    #[test]
    fn cache_lru_eviction() {
        let mut cache = OpCache::new(2);
        
        cache.insert(OpKey { op_id: 1, param_hash: 1, input_version: 1 }, vec![1], 1, 1);
        cache.insert(OpKey { op_id: 2, param_hash: 2, input_version: 1 }, vec![2], 1, 1);
        cache.insert(OpKey { op_id: 3, param_hash: 3, input_version: 1 }, vec![3], 1, 1);
        
        // 第1个应该被淘汰
        assert!(cache.get(&OpKey { op_id: 1, param_hash: 1, input_version: 1 }).is_none());
        // 第2、3个仍在
        assert!(cache.get(&OpKey { op_id: 2, param_hash: 2, input_version: 1 }).is_some());
        assert!(cache.get(&OpKey { op_id: 3, param_hash: 3, input_version: 1 }).is_some());
    }

    #[test]
    fn cache_invalidate_by_input() {
        let mut cache = OpCache::new(10);
        
        cache.insert(OpKey { op_id: 1, param_hash: 1, input_version: 10 }, vec![1], 1, 1);
        cache.insert(OpKey { op_id: 2, param_hash: 2, input_version: 20 }, vec![2], 1, 1);
        
        // 失效 input_version=10
        cache.invalidate_by_input(10);
        
        assert!(cache.get(&OpKey { op_id: 1, param_hash: 1, input_version: 10 }).is_none());
        assert!(cache.get(&OpKey { op_id: 2, param_hash: 2, input_version: 20 }).is_some());
    }

    #[test]
    fn cache_hit_rate() {
        let mut cache = OpCache::new(10);
        let key = OpKey { op_id: 1, param_hash: 1, input_version: 1 };
        
        cache.get(&key);  // miss
        cache.insert(key.clone(), vec![1], 1, 1);
        cache.get(&key);  // hit
        cache.get(&key);  // hit
        
        // 2/3 ≈ 0.67
        assert!((cache.hit_rate() - 0.667).abs() < 0.01);
    }

    #[test]
    fn hash_params_is_stable_and_distinguishes() {
        assert_eq!(hash_params(&[1, 2, 3]), hash_params(&[1, 2, 3]));
        assert_ne!(hash_params(&[1, 2, 3]), hash_params(&[1, 2, 4]));
        assert_ne!(hash_params(&[3, 2, 1]), hash_params(&[1, 2, 3]));
    }

    #[test]
    fn reinserting_a_key_does_not_evict_another_entry() {
        let mut cache = OpCache::new(2);
        let a = OpKey { op_id: 1, param_hash: 1, input_version: 1 };
        let b = OpKey { op_id: 2, param_hash: 2, input_version: 1 };
        cache.insert(a.clone(), vec![1], 1, 1);
        cache.insert(b.clone(), vec![2], 1, 1);
        cache.insert(a.clone(), vec![3], 1, 1);
        assert_eq!(cache.len(), 2);
        assert!(cache.get(&a).is_some());
        assert!(cache.get(&b).is_some());
    }

    #[test]
    fn stats_reset_on_clear() {
        let mut cache = OpCache::new(4);
        let key = OpKey { op_id: 1, param_hash: 1, input_version: 1 };
        cache.get(&key);
        cache.insert(key.clone(), vec![1], 1, 1);
        cache.get(&key);
        assert_eq!(cache.hits(), 1);
        assert_eq!(cache.misses(), 1);
        assert_eq!(cache.len(), 1);
        cache.clear();
        assert_eq!(cache.len(), 0);
        assert_eq!(cache.hits(), 0);
        assert_eq!(cache.misses(), 0);
        assert!(cache.is_empty());
    }

    #[test]
    fn zero_capacity_never_stores_entries() {
        let mut cache = OpCache::new(0);
        let key = OpKey { op_id: 1, param_hash: 1, input_version: 1 };
        cache.insert(key.clone(), vec![1], 1, 1);
        assert!(cache.get(&key).is_none());
        assert_eq!(cache.len(), 0);
    }
}
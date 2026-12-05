use crate::board::EdgeId;

const BITS_PER_WORD: usize = u64::BITS as usize;

/// A set of edges as one bit per edge id, sized from the board.
#[derive(Debug, Clone, PartialEq, Eq)]
pub(crate) struct EdgeSet {
    words: Vec<u64>,
}

impl EdgeSet {
    /// An empty set for a board with `edges` edges.
    pub(crate) fn for_edges(edges: usize) -> EdgeSet {
        EdgeSet {
            words: vec![0; edges.div_ceil(BITS_PER_WORD)],
        }
    }

    /// Ids beyond the board's edges are never contained.
    pub(crate) fn contains(&self, edge: EdgeId) -> bool {
        let (word, bit) = position(edge);
        self.words
            .get(word)
            .is_some_and(|value| value & (1 << bit) != 0)
    }

    /// Ids beyond the board's edges change nothing.
    pub(crate) fn insert(&mut self, edge: EdgeId) {
        let (word, bit) = position(edge);
        if let Some(value) = self.words.get_mut(word) {
            *value |= 1 << bit;
        }
    }

    pub(crate) fn remove(&mut self, edge: EdgeId) {
        let (word, bit) = position(edge);
        if let Some(value) = self.words.get_mut(word) {
            *value &= !(1 << bit);
        }
    }
}

fn position(edge: EdgeId) -> (usize, usize) {
    let index = usize::from(edge.0);
    (index / BITS_PER_WORD, index % BITS_PER_WORD)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn ids_on_both_sides_of_word_boundaries_are_independent() {
        let mut set = EdgeSet::for_edges(300);
        let ids = [0, 63, 64, 127, 128, 255, 299].map(EdgeId);
        for id in ids {
            set.insert(id);
        }
        for neighbour in [1, 62, 65, 126, 129, 254, 298].map(EdgeId) {
            assert!(!set.contains(neighbour), "{neighbour:?}");
        }
        set.remove(EdgeId(128));
        assert!(!set.contains(EdgeId(128)));
        assert!(ids
            .iter()
            .filter(|id| **id != EdgeId(128))
            .all(|id| set.contains(*id)));
        assert!(!set.contains(EdgeId(300)));
    }
}

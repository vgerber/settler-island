use schemars::JsonSchema;
use serde::{Deserialize, Serialize};

use crate::error::GameError;

// The declaration order is the order of `ALL` and of `ResourceCounts`; not a doc comment, which would enter the schema.
#[derive(
    Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize, JsonSchema,
)]
#[repr(u8)]
pub enum Resource {
    Clay,
    Wood,
    Sheep,
    Wheat,
    Ore,
}

impl Resource {
    pub const ALL: [Resource; 5] = [
        Resource::Clay,
        Resource::Wood,
        Resource::Sheep,
        Resource::Wheat,
        Resource::Ore,
    ];

    /// The position in `ALL` and in `ResourceCounts`.
    pub const fn index(self) -> usize {
        self as usize
    }
}

/// What a city on a wood, sheep or ore tile yields besides one resource under Tide and Watchfires; each raises one
/// improvement track.
#[derive(
    Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Serialize, Deserialize, JsonSchema,
)]
#[repr(u8)]
pub enum Commodity {
    Resin,
    Sailcloth,
    Ironware,
}

impl Commodity {
    pub const ALL: [Commodity; 3] = [Commodity::Resin, Commodity::Sailcloth, Commodity::Ironware];

    /// The position in `ALL` and in `CommodityCounts`.
    pub const fn index(self) -> usize {
        self as usize
    }

    /// Resin from wood, sailcloth from sheep, ironware from ore; clay and wheat yield none.
    pub fn from_resource(resource: Resource) -> Option<Commodity> {
        match resource {
            Resource::Wood => Some(Commodity::Resin),
            Resource::Sheep => Some(Commodity::Sailcloth),
            Resource::Ore => Some(Commodity::Ironware),
            Resource::Clay | Resource::Wheat => None,
        }
    }
}

/// The methods of a counts type over the card kind `$kind`, held as `[u8; $size]` in the order of `$kind::ALL`.
macro_rules! card_counts {
    ($counts:ident, $kind:ident, $size:literal) => {
        impl $counts {
            pub const EMPTY: $counts = $counts([0; $size]);

            pub const fn new(counts: [u8; $size]) -> Self {
                $counts(counts)
            }

            /// Names the kind, so call sites need no positional array: `EMPTY.with(Wheat, 2).with(Ore, 3)`.
            pub const fn with(self, kind: $kind, amount: u8) -> Self {
                let mut counts = self.0;
                counts[kind.index()] = amount;
                $counts(counts)
            }

            pub const fn single(kind: $kind, amount: u8) -> Self {
                $counts::EMPTY.with(kind, amount)
            }

            pub fn get(&self, kind: $kind) -> u8 {
                self.0[kind.index()]
            }

            pub fn set(&mut self, kind: $kind, amount: u8) {
                self.0[kind.index()] = amount;
            }

            pub fn total(&self) -> u32 {
                self.0.iter().map(|count| u32::from(*count)).sum()
            }

            pub fn is_empty(&self) -> bool {
                self.total() == 0
            }

            pub fn contains(&self, other: &$counts) -> bool {
                $kind::ALL
                    .iter()
                    .all(|kind| self.get(*kind) >= other.get(*kind))
            }

            pub fn checked_add(&self, other: &$counts) -> Option<$counts> {
                let mut sum = *self;
                for kind in $kind::ALL {
                    sum.set(kind, self.get(kind).checked_add(other.get(kind))?);
                }
                Some(sum)
            }

            /// Removes all of `other` or nothing.
            pub fn try_remove(&mut self, other: &$counts) -> Result<(), GameError> {
                if !self.contains(other) {
                    return Err(GameError::NotEnoughResources);
                }
                for kind in $kind::ALL {
                    self.set(kind, self.get(kind) - other.get(kind));
                }
                Ok(())
            }

            pub(crate) const fn to_array(self) -> [u8; $size] {
                self.0
            }

            /// Adds `other`; saturates, which cannot happen in a game because far fewer cards exist.
            pub(crate) fn deposit(&mut self, other: &$counts) {
                for kind in $kind::ALL {
                    self.set(kind, self.get(kind).saturating_add(other.get(kind)));
                }
            }

            /// Every way to pick exactly `count` cards out of these counts (discards from a hand, lode picks from
            /// the bank).
            pub(crate) fn selections(&self, count: u8) -> Vec<$counts> {
                let mut found = Vec::new();
                collect_selections(&self.0, 0, count, [0; $size], &mut found);
                found.into_iter().map($counts).collect()
            }
        }
    };
}

/// Counts per resource, in the order of `Resource::ALL`.
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq, Hash, Serialize, Deserialize, JsonSchema)]
pub struct ResourceCounts([u8; 5]);

card_counts!(ResourceCounts, Resource, 5);

/// Counts per commodity, in the order of `Commodity::ALL`.
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq, Hash, Serialize, Deserialize, JsonSchema)]
pub struct CommodityCounts([u8; 3]);

card_counts!(CommodityCounts, Commodity, 3);

/// Resources and commodities together: a hand, a payment or one side of a trade. Commodities stay empty in classic
/// games.
#[derive(Debug, Clone, Copy, Default, PartialEq, Eq)]
pub(crate) struct Cards {
    pub resources: ResourceCounts,
    pub commodities: CommodityCounts,
}

impl Cards {
    pub(crate) fn new(resources: ResourceCounts, commodities: CommodityCounts) -> Cards {
        Cards {
            resources,
            commodities,
        }
    }

    pub(crate) fn total(&self) -> u32 {
        self.resources.total() + self.commodities.total()
    }

    pub(crate) fn is_empty(&self) -> bool {
        self.total() == 0
    }

    pub(crate) fn contains(&self, other: &Cards) -> bool {
        self.resources.contains(&other.resources) && self.commodities.contains(&other.commodities)
    }

    /// Whether some resource or commodity appears on both sides.
    pub(crate) fn shares_a_kind(&self, other: &Cards) -> bool {
        let resource = Resource::ALL
            .iter()
            .any(|kind| self.resources.get(*kind) > 0 && other.resources.get(*kind) > 0);
        let commodity = Commodity::ALL
            .iter()
            .any(|kind| self.commodities.get(*kind) > 0 && other.commodities.get(*kind) > 0);
        resource || commodity
    }
}

/// Fills `found` with every array that sums to `left` from `index` on and stays within `counts` slot by slot.
fn collect_selections<const SIZE: usize>(
    counts: &[u8; SIZE],
    index: usize,
    left: u8,
    chosen: [u8; SIZE],
    found: &mut Vec<[u8; SIZE]>,
) {
    let Some(available) = counts.get(index).copied() else {
        if left == 0 {
            found.push(chosen);
        }
        return;
    };
    for take in 0..=available.min(left) {
        let mut next = chosen;
        next[index] = take;
        collect_selections(counts, index + 1, left - take, next, found);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn try_remove_is_all_or_nothing() {
        let mut hand = ResourceCounts::new([1, 1, 0, 0, 0]);
        let cost = ResourceCounts::new([1, 1, 1, 0, 0]);

        assert_eq!(hand.try_remove(&cost), Err(GameError::NotEnoughResources));
        assert_eq!(hand, ResourceCounts::new([1, 1, 0, 0, 0]));

        hand.set(Resource::Sheep, 2);
        assert_eq!(hand.try_remove(&cost), Ok(()));
        assert_eq!(hand, ResourceCounts::new([0, 0, 1, 0, 0]));
    }

    #[test]
    fn index_follows_the_order_of_all() {
        for (position, resource) in Resource::ALL.into_iter().enumerate() {
            assert_eq!(resource.index(), position);
        }
    }

    #[test]
    fn with_names_each_resource() {
        const COST: ResourceCounts = ResourceCounts::EMPTY
            .with(Resource::Wheat, 2)
            .with(Resource::Ore, 3);

        assert_eq!(COST, ResourceCounts::new([0, 0, 0, 2, 3]));
    }

    #[test]
    fn checked_add_rejects_overflow_in_any_resource() {
        let full_ore = ResourceCounts::single(Resource::Ore, u8::MAX);

        assert_eq!(
            full_ore.checked_add(&ResourceCounts::single(Resource::Ore, 1)),
            None
        );
        assert_eq!(
            full_ore.checked_add(&ResourceCounts::single(Resource::Clay, 1)),
            Some(ResourceCounts::new([1, 0, 0, 0, u8::MAX]))
        );
    }
}

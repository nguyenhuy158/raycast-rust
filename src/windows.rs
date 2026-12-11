#[derive(Clone, Copy, Debug, PartialEq, uniffi::Record)]
pub struct WindowRect {
    pub x: f64,
    pub y: f64,
    pub width: f64,
    pub height: f64,
}

#[derive(uniffi::Record)]
pub struct WindowDisplay {
    pub frame: WindowRect,
    pub work: WindowRect,
}

#[derive(Clone, Copy, uniffi::Enum)]
pub enum WindowPlacement {
    LeftHalf,
    RightHalf,
    TopHalf,
    BottomHalf,
    TopLeftQuarter,
    TopRightQuarter,
    BottomLeftQuarter,
    BottomRightQuarter,
    FirstThird,
    CenterThird,
    LastThird,
    FirstTwoThirds,
    LastTwoThirds,
    TopLeftSixth,
    TopCenterSixth,
    TopRightSixth,
    BottomLeftSixth,
    BottomCenterSixth,
    BottomRightSixth,
    Maximize,
    Center,
    NextDisplay,
    PreviousDisplay,
}

impl WindowRect {
    fn valid(&self) -> bool {
        [self.x, self.y, self.width, self.height]
            .into_iter()
            .all(f64::is_finite)
            && self.width > 0.0
            && self.height > 0.0
    }

    fn near(self, other: Self) -> bool {
        const FRAME_TOLERANCE: f64 = 1.0;
        [
            self.x - other.x,
            self.y - other.y,
            self.width - other.width,
            self.height - other.height,
        ]
        .into_iter()
        .all(|delta| delta.abs() <= FRAME_TOLERANCE)
    }

    fn overlap(&self, other: &Self) -> f64 {
        let w = (self.x + self.width).min(other.x + other.width) - self.x.max(other.x);
        let h = (self.y + self.height).min(other.y + other.height) - self.y.max(other.y);
        w.max(0.0) * h.max(0.0)
    }

    fn distance(&self, point: (f64, f64)) -> f64 {
        let dx = point.0 - point.0.clamp(self.x, self.x + self.width);
        let dy = point.1 - point.1.clamp(self.y, self.y + self.height);
        dx * dx + dy * dy
    }
}

#[uniffi::export]
pub fn window_frame(
    window: WindowRect,
    displays: Vec<WindowDisplay>,
    placement: WindowPlacement,
    window_gap: u32,
    screen_gap: u32,
) -> Option<WindowRect> {
    if !window.valid() {
        return None;
    }
    let center = (
        window.x + window.width / 2.0,
        window.y + window.height / 2.0,
    );
    let displays: Vec<_> = displays
        .into_iter()
        .filter(|d| d.frame.valid() && d.work.valid())
        .collect();
    let (index, source) = displays.iter().enumerate().max_by(|(_, a), (_, b)| {
        window
            .overlap(&a.frame)
            .total_cmp(&window.overlap(&b.frame))
            .then_with(|| {
                b.frame
                    .distance(center)
                    .total_cmp(&a.frame.distance(center))
            })
    })?;
    use WindowPlacement::*;
    if matches!(placement, NextDisplay | PreviousDisplay) {
        if displays.len() < 2 {
            return None;
        }
        let offset = if matches!(placement, NextDisplay) {
            1
        } else {
            displays.len() - 1
        };
        let destination = displays[(index + offset) % displays.len()].work;
        for tile in [
            Maximize,
            LeftHalf,
            RightHalf,
            TopHalf,
            BottomHalf,
            TopLeftQuarter,
            TopRightQuarter,
            BottomLeftQuarter,
            BottomRightQuarter,
            FirstThird,
            CenterThird,
            LastThird,
            FirstTwoThirds,
            LastTwoThirds,
            TopLeftSixth,
            TopCenterSixth,
            TopRightSixth,
            BottomLeftSixth,
            BottomCenterSixth,
            BottomRightSixth,
        ] {
            let original = tile_frame(window, source.work, tile, window_gap, screen_gap);
            if original.is_some_and(|frame| frame.near(window)) {
                return tile_frame(window, destination, tile, window_gap, screen_gap);
            }
        }
        let scale = (destination.width / window.width)
            .min(destination.height / window.height)
            .min(1.0);
        let width = window.width * scale;
        let height = window.height * scale;
        let offset = |position: f64, available: f64, space: f64| {
            if available > 0.0 {
                (position / available).clamp(0., 1.) * space
            } else {
                space / 2.
            }
        };
        return Some(WindowRect {
            x: destination.x
                + offset(
                    window.x - source.work.x,
                    source.work.width - window.width,
                    (destination.width - width).max(0.),
                )
                .round(),
            y: destination.y
                + offset(
                    window.y - source.work.y,
                    source.work.height - window.height,
                    (destination.height - height).max(0.),
                )
                .round(),
            width,
            height,
        });
    }
    tile_frame(window, source.work, placement, window_gap, screen_gap)
}

fn tile_frame(
    window: WindowRect,
    area: WindowRect,
    placement: WindowPlacement,
    window_gap: u32,
    screen_gap: u32,
) -> Option<WindowRect> {
    let mut target = area;
    use WindowPlacement::*;
    if matches!(placement, Center) {
        target.width = window.width;
        target.height = window.height;
        target.x += ((area.width - window.width) / 2.0).floor();
        target.y += ((area.height - window.height) / 2.0).floor();
    } else {
        let horizontal = match placement {
            LeftHalf | TopLeftQuarter | BottomLeftQuarter => (0, 1, 2),
            RightHalf | TopRightQuarter | BottomRightQuarter => (1, 2, 2),
            FirstThird | TopLeftSixth | BottomLeftSixth => (0, 1, 3),
            CenterThird | TopCenterSixth | BottomCenterSixth => (1, 2, 3),
            LastThird | TopRightSixth | BottomRightSixth => (2, 3, 3),
            FirstTwoThirds => (0, 2, 3),
            LastTwoThirds => (1, 3, 3),
            _ => (0, 1, 1),
        };
        let vertical = match placement {
            TopHalf | TopLeftQuarter | TopRightQuarter | TopLeftSixth | TopCenterSixth
            | TopRightSixth => (0, 1, 2),
            BottomHalf | BottomLeftQuarter | BottomRightQuarter | BottomLeftSixth
            | BottomCenterSixth | BottomRightSixth => (1, 2, 2),
            _ => (0, 1, 1),
        };
        (target.x, target.width) =
            tile_axis(area.x, area.width, horizontal, window_gap, screen_gap);
        (target.y, target.height) =
            tile_axis(area.y, area.height, vertical, window_gap, screen_gap);
    }
    target.valid().then_some(target)
}

fn tile_axis(
    origin: f64,
    extent: f64,
    (start, end, cells): (u32, u32, u32),
    window_gap: u32,
    screen_gap: u32,
) -> (f64, f64) {
    let cells = f64::from(cells);
    let margin = f64::from(screen_gap).min(((extent - cells) / 2.0).floor().max(0.0));
    let inner = extent - 2.0 * margin;
    let gap = if cells > 1.0 {
        f64::from(window_gap).min(((inner - cells) / (cells - 1.0)).floor().max(0.0))
    } else {
        0.0
    };
    let boundary = |index| ((inner + gap) * f64::from(index) / cells).floor();
    let left = boundary(start);
    let right = if f64::from(end) == cells {
        inner
    } else {
        boundary(end) - gap
    };
    (origin + margin + left, right - left)
}

#[cfg(test)]
mod tests {
    use super::*;
    fn rect(x: f64, y: f64, width: f64, height: f64) -> WindowRect {
        WindowRect {
            x,
            y,
            width,
            height,
        }
    }
    #[test]
    fn cycles_displays_with_tiled_and_floating_windows() {
        let small = rect(-800., -100., 800., 600.);
        let large = rect(0., 25., 1440., 900.);
        let upper = rect(0., -800., 1200., 800.);
        let move_to = |frame, direction| {
            window_frame(
                frame,
                [large, small, upper]
                    .map(|work| WindowDisplay { frame: work, work })
                    .into(),
                direction,
                8,
                12,
            )
            .unwrap()
        };
        let half = tile_frame(large, large, WindowPlacement::LeftHalf, 8, 12).unwrap();
        assert_eq!(
            move_to(half, WindowPlacement::NextDisplay),
            tile_frame(small, small, WindowPlacement::LeftHalf, 8, 12).unwrap()
        );
        let floating = rect(620., 375., 200., 200.);
        assert_eq!(
            move_to(floating, WindowPlacement::NextDisplay),
            rect(-500., 100., 200., 200.)
        );
        let previous = move_to(floating, WindowPlacement::PreviousDisplay);
        assert_eq!(previous, rect(500., -500., 200., 200.));
        assert_eq!(move_to(previous, WindowPlacement::NextDisplay), floating);
        let oversized = move_to(rect(0., 50., 1000., 500.), WindowPlacement::NextDisplay);
        assert_eq!((oversized.width, oversized.height), (800., 400.));
        assert!(window_frame(
            floating,
            vec![WindowDisplay {
                frame: large,
                work: large
            }],
            WindowPlacement::NextDisplay,
            0,
            0
        )
        .is_none());
    }

    #[test]
    fn gaps_separate_adjacent_regions_and_keep_the_external_margin() {
        let area = rect(-1200., 34., 1199., 951.);
        let window = rect(-750., 100., 640., 480.);
        let place = |placement, between, edge| {
            window_frame(
                window,
                vec![WindowDisplay {
                    frame: area,
                    work: area,
                }],
                placement,
                between,
                edge,
            )
            .unwrap()
        };
        let left = place(WindowPlacement::TopLeftSixth, 9, 16);
        let middle = place(WindowPlacement::TopCenterSixth, 9, 16);
        let right = place(WindowPlacement::TopRightSixth, 9, 16);
        let bottom = place(WindowPlacement::BottomCenterSixth, 9, 16);
        assert_eq!(left.x - area.x, 16.);
        assert_eq!(area.x + area.width - right.x - right.width, 16.);
        assert_eq!(middle.x - left.x - left.width, 9.);
        assert_eq!(right.x - middle.x - middle.width, 9.);
        assert_eq!(bottom.y - middle.y - middle.height, 9.);
        assert_eq!(
            place(WindowPlacement::Maximize, 9, 16),
            rect(-1184., 50., 1167., 919.)
        );
        assert_eq!(
            place(WindowPlacement::Center, 9, 16),
            place(WindowPlacement::Center, 0, 0)
        );
        assert!(place(WindowPlacement::TopCenterSixth, u32::MAX, u32::MAX).valid());
    }

    #[test]
    fn tiles_visible_area_and_preserves_odd_edges() {
        let primary = rect(0., 0., 1000., 800.);
        let secondary = rect(-1200., -200., 1200., 1000.);
        let work = rect(-1199., -180., 1199., 951.);
        let source = rect(-500., 0., 700., 440.);
        for (action, expected) in [
            (WindowPlacement::LeftHalf, rect(-1199., -180., 599., 951.)),
            (WindowPlacement::RightHalf, rect(-600., -180., 600., 951.)),
            (WindowPlacement::TopHalf, rect(-1199., -180., 1199., 475.)),
            (WindowPlacement::BottomHalf, rect(-1199., 295., 1199., 476.)),
            (
                WindowPlacement::TopLeftQuarter,
                rect(-1199., -180., 599., 475.),
            ),
            (
                WindowPlacement::TopRightQuarter,
                rect(-600., -180., 600., 475.),
            ),
            (
                WindowPlacement::BottomLeftQuarter,
                rect(-1199., 295., 599., 476.),
            ),
            (
                WindowPlacement::BottomRightQuarter,
                rect(-600., 295., 600., 476.),
            ),
            (WindowPlacement::FirstThird, rect(-1199., -180., 399., 951.)),
            (WindowPlacement::CenterThird, rect(-800., -180., 400., 951.)),
            (WindowPlacement::LastThird, rect(-400., -180., 400., 951.)),
            (
                WindowPlacement::FirstTwoThirds,
                rect(-1199., -180., 799., 951.),
            ),
            (
                WindowPlacement::LastTwoThirds,
                rect(-800., -180., 800., 951.),
            ),
            (
                WindowPlacement::TopLeftSixth,
                rect(-1199., -180., 399., 475.),
            ),
            (
                WindowPlacement::TopCenterSixth,
                rect(-800., -180., 400., 475.),
            ),
            (
                WindowPlacement::TopRightSixth,
                rect(-400., -180., 400., 475.),
            ),
            (
                WindowPlacement::BottomLeftSixth,
                rect(-1199., 295., 399., 476.),
            ),
            (
                WindowPlacement::BottomCenterSixth,
                rect(-800., 295., 400., 476.),
            ),
            (
                WindowPlacement::BottomRightSixth,
                rect(-400., 295., 400., 476.),
            ),
            (WindowPlacement::Center, rect(-950., 75., 700., 440.)),
            (WindowPlacement::Maximize, work),
        ] {
            let displays = vec![
                WindowDisplay {
                    frame: primary,
                    work: primary,
                },
                WindowDisplay {
                    frame: secondary,
                    work,
                },
            ];
            assert_eq!(window_frame(source, displays, action, 0, 0), Some(expected));
        }
    }
}

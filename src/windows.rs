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
}

impl WindowRect {
    fn valid(&self) -> bool {
        [self.x, self.y, self.width, self.height]
            .into_iter()
            .all(f64::is_finite)
            && self.width > 0.0
            && self.height > 0.0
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
) -> Option<WindowRect> {
    if !window.valid() {
        return None;
    }
    let center = (
        window.x + window.width / 2.0,
        window.y + window.height / 2.0,
    );
    let area = displays
        .into_iter()
        .filter(|d| d.frame.valid() && d.work.valid())
        .max_by(|a, b| {
            window
                .overlap(&a.frame)
                .total_cmp(&window.overlap(&b.frame))
                .then_with(|| {
                    b.frame
                        .distance(center)
                        .total_cmp(&a.frame.distance(center))
                })
        })?
        .work;
    let mut target = area;
    use WindowPlacement::*;
    let half_w = (area.width / 2.0).floor();
    let half_h = (area.height / 2.0).floor();
    let third = (area.width / 3.0).floor();
    let two_thirds = (area.width * (2.0 / 3.0)).floor();
    let (left, right) = match placement {
        LeftHalf | TopLeftQuarter | BottomLeftQuarter => (0.0, half_w),
        RightHalf | TopRightQuarter | BottomRightQuarter => (half_w, area.width),
        FirstThird | TopLeftSixth | BottomLeftSixth => (0.0, third),
        CenterThird | TopCenterSixth | BottomCenterSixth => (third, two_thirds),
        LastThird | TopRightSixth | BottomRightSixth => (two_thirds, area.width),
        FirstTwoThirds => (0.0, two_thirds),
        LastTwoThirds => (third, area.width),
        _ => (0.0, area.width),
    };
    target.x += left;
    target.width = right - left;
    match placement {
        TopHalf | TopLeftQuarter | TopRightQuarter | TopLeftSixth | TopCenterSixth
        | TopRightSixth => target.height = half_h,
        BottomHalf | BottomLeftQuarter | BottomRightQuarter | BottomLeftSixth
        | BottomCenterSixth | BottomRightSixth => {
            target.y += half_h;
            target.height -= half_h;
        }
        _ => {}
    }
    if matches!(placement, Center) {
        target.width = window.width;
        target.height = window.height;
        target.x += ((area.width - window.width) / 2.0).floor();
        target.y += ((area.height - window.height) / 2.0).floor();
    }
    target.valid().then_some(target)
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
            assert_eq!(window_frame(source, displays, action), Some(expected));
        }
    }
}

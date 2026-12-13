import unittest

from scripts.run_preprocessing_experiments import byte_metrics, crop_pixels, crop_rgb8, float_metrics


class PreprocessingExperimentTests(unittest.TestCase):
    def test_byte_metrics_reports_changed_pixel_count_and_channel_delta(self):
        metrics = byte_metrics(bytes([10, 20, 30]), bytes([10, 22, 27]))

        self.assertEqual(metrics["element_count"], 3)
        self.assertEqual(metrics["different_elements"], 2)
        self.assertEqual(metrics["different_pixels"], 1)
        self.assertEqual(metrics["max_absolute_difference"], 3)
        self.assertEqual(metrics["mean_absolute_difference"], 5 / 3)

    def test_float_metrics_handles_identical_tensors(self):
        metrics = float_metrics([1.0, -2.0, 3.5], [1.0, -2.0, 3.5])

        self.assertEqual(metrics["max_absolute_difference"], 0.0)
        self.assertEqual(metrics["mean_absolute_difference"], 0.0)
        self.assertEqual(metrics["cosine_similarity"], 1.0)

    def test_crop_pixels_uses_floor_ceil_half_open_bounds(self):
        self.assertEqual(
            crop_pixels([0.11, 0.19, 0.89, 0.81], width=960, height=720),
            [105, 136, 855, 584],
        )

    def test_crop_rgb8_uses_half_open_row_major_bounds(self):
        rgb = bytes(range(4 * 3 * 3))

        cropped = crop_rgb8(rgb, width=4, height=3, bounds=[1, 1, 3, 3])

        self.assertEqual(
            cropped,
            bytes([15, 16, 17, 18, 19, 20, 27, 28, 29, 30, 31, 32]),
        )

    def test_metric_rejects_shape_mismatch(self):
        with self.assertRaises(ValueError):
            byte_metrics(b"\x00\x01", b"\x00")


if __name__ == "__main__":
    unittest.main()

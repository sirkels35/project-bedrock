# ---------------------------------------------------------------------------
# ElastiCache for Redis: the cart service's managed data store
# ---------------------------------------------------------------------------

resource "aws_elasticache_subnet_group" "cart" {
  name       = "bedrock-cache-subnets"
  subnet_ids = [for s in aws_subnet.private : s.id]
}

resource "aws_security_group" "cache" {
  name        = "bedrock-cache-sg"
  description = "Redis access from inside the VPC only"
  vpc_id      = aws_vpc.main.id

  ingress {
    description = "Redis from the VPC"
    from_port   = 6379
    to_port     = 6379
    protocol    = "tcp"
    cidr_blocks = ["10.0.0.0/16"]
  }

  tags = {
    Name = "bedrock-cache-sg"
  }
}

# No `port` argument: AWS defaults to 6379, and the emulator assigns a random
# port, so setting it would show a change on every plan.
resource "aws_elasticache_cluster" "cart" {
  cluster_id                 = "bedrock-cart-redis"
  engine                     = "redis"
  node_type                  = "cache.t4g.micro"
  num_cache_nodes            = 1
  subnet_group_name          = aws_elasticache_subnet_group.cart.name
  security_group_ids         = [aws_security_group.cache.id]
  transit_encryption_enabled = false # the cart service only speaks plain Redis
}
